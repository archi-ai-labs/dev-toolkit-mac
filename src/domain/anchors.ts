import { livePlanFor } from './breakPlan';
import { DomainError } from './errors';
import { canAnchor } from './rhythm';
import { covers, currentLevel, DAILY, isPaused, scheduleDays, scheduleOn } from './schedule';
import { sortedEntries, wakeEntry } from './scorecard';
import { isVagueAnchor, naturalPair, samePlace } from './text';
import { DAY_PARTS, dayPartAt, type DayPart } from './time';
import type {
  AnchorIssue,
  AnchorRef,
  AppData,
  Candidate,
  CandidateReason,
  DateKey,
  Habit,
  HabitDraft,
  Id,
  Minute,
  Rating,
  Schedule,
  ScorecardEntry,
} from './types';

// Habit stacking: what a new habit can be attached to. SPEC §8.7 (scoring table, buckets,
// reason copy keys) and the structural invariant: a habit's position is derived only from
// `anchor` + `stackOrder`. An entry with a live break plan is never a new anchor (SPEC §13.6
// "Interaction with anchors"); habits already under it stay where they are.

/** A habit's own duration when it anchors the next one: the two-minute version. */
const HABIT_MINUTES = 2;
const WEEKDAYS: Schedule = { kind: 'weekdays' };

const wrapMin = (m: number): Minute => ((m % 1440) + 1440) % 1440;

/** Both undefined counts as the same (no anchor). */
export function sameRef(a: AnchorRef | undefined, b: AnchorRef | undefined): boolean {
  if (!a || !b) return a === b;
  return a.type === b.type && a.id === b.id;
}

/** The entry an entry ref points at (archived entries included, so history resolves). */
export function resolveEntry(data: AppData, ref: AnchorRef): ScorecardEntry | undefined {
  return ref.type === 'entry' ? data.entries[ref.id] : undefined;
}

/** The entry at the root of the chain under `ref` (the entry itself for an entry ref). */
export function chainRoot(data: AppData, ref: AnchorRef): ScorecardEntry | undefined {
  let cur = ref;
  const seen = new Set<Id>();
  while (cur.type === 'habit') {
    const h = data.habits[cur.id];
    if (!h || seen.has(h.id)) return undefined;
    seen.add(h.id);
    cur = h.anchor;
  }
  return data.entries[cur.id];
}

/** Entry label, or the anchor habit's current two-minute text on `today`. '' if unresolvable. */
export function anchorLabel(data: AppData, ref: AnchorRef, today: DateKey): string {
  if (ref.type === 'entry') return data.entries[ref.id]?.label ?? '';
  const h = data.habits[ref.id];
  return h ? currentLevel(h, today).text : '';
}

export function anchorKindOf(data: AppData, ref: AnchorRef): 'action' | 'event' | 'habit' {
  return ref.type === 'habit' ? 'habit' : (data.entries[ref.id]?.kind ?? 'action');
}

/** Entry schedule, or the anchor habit's schedule on `today`. */
export function anchorScheduleOn(data: AppData, ref: AnchorRef, today: DateKey): Schedule {
  if (ref.type === 'entry') return data.entries[ref.id]?.schedule ?? DAILY;
  const h = data.habits[ref.id];
  return h ? scheduleOn(h, today) : DAILY;
}

/** Entry location, or the anchor habit's own location (you are where you just did it). */
export function anchorLocation(data: AppData, ref: AnchorRef): string | undefined {
  const raw = ref.type === 'entry' ? data.entries[ref.id]?.location : data.habits[ref.id]?.location;
  const loc = raw?.trim();
  return loc ? loc : undefined;
}

function entryEnd(e: ScorecardEntry | undefined): Minute | undefined {
  return e?.timeMin === undefined ? undefined : wrapMin(e.timeMin + (e.durationMin ?? 0));
}

/** anchorEnd for any number of refs into one document. Each habit's end is worked out once and kept,
 *  so the ends of a whole day cost O(H) where separate anchorEnd calls cost O(H × chain depth). The
 *  chain is walked in a loop, not recursively, so no depth overflows the stack. Build one per document:
 *  the kept ends go stale once the document changes. */
export function anchorEnds(data: AppData): (ref: AnchorRef) => Minute | undefined {
  const ends = new Map<Id, Minute | undefined>();
  return (ref) => {
    // Up the chain to a known end: an entry, a habit with its own time, one already worked out, or a
    // dead end (an unknown habit, or a loop in corrupted data, which leaves every habit on it unknown).
    const path: Id[] = [];
    const onPath = new Set<Id>();
    let base: Minute | undefined;
    let cur = ref;
    for (;;) {
      if (cur.type === 'entry') {
        base = entryEnd(data.entries[cur.id]);
        break;
      }
      if (ends.has(cur.id)) {
        base = ends.get(cur.id);
        break;
      }
      const h = data.habits[cur.id];
      if (!h || onPath.has(h.id)) {
        base = undefined;
        break;
      }
      path.push(h.id);
      onPath.add(h.id);
      if (h.timeMin !== undefined) {
        base = h.timeMin;
        break;
      }
      cur = h.anchor;
    }
    // Back down: each habit ends HABIT_MINUTES after what it follows, wrapped at every step in the same
    // order the chain reads, so a fractional duration rounds the same way whatever the walk.
    let end = base;
    for (let i = path.length - 1; i >= 0; i--) {
      end = end === undefined ? undefined : wrapMin(end + HABIT_MINUTES);
      ends.set(path[i] as Id, end);
    }
    return end;
  };
}

/** entry: timeMin + (durationMin ?? 0); habit: effectiveTime(habit) + 2; undefined if unknown anywhere. */
export function anchorEnd(data: AppData, ref: AnchorRef): Minute | undefined {
  return anchorEnds(data)(ref);
}

/** h.timeMin ?? anchorEnd(h.anchor). A chain that loops back to `h` has no end, as does any loop. */
export function effectiveTime(data: AppData, h: Habit): Minute | undefined {
  return h.timeMin ?? anchorEnd(data, h.anchor);
}

const byStack = (a: Habit, b: Habit) =>
  a.stackOrder - b.stackOrder ||
  (a.createdAt < b.createdAt ? -1 : a.createdAt > b.createdAt ? 1 : 0) ||
  (a.id < b.id ? -1 : a.id > b.id ? 1 : 0);

/** Non-retired habits anchored directly to `ref`, by (stackOrder, createdAt). */
export function childrenOf(data: AppData, ref: AnchorRef): Habit[] {
  return Object.values(data.habits)
    .filter((h) => h.lifecycle !== 'retired' && sameRef(h.anchor, ref))
    .sort(byStack);
}

const refKey = (ref: AnchorRef) => `${ref.type}:${ref.id}`;

/** childrenOf for every ref at once, in one pass over the habits: walking a whole day with childrenOf
 *  rescans every habit at every node, which is O(H²). Refs without children are absent. */
function childrenIndex(data: AppData): Map<string, Habit[]> {
  const index = new Map<string, Habit[]>();
  for (const h of Object.values(data.habits)) {
    if (h.lifecycle === 'retired') continue;
    const key = refKey(h.anchor);
    const kids = index.get(key);
    if (kids) kids.push(h);
    else index.set(key, [h]);
  }
  for (const kids of index.values()) kids.sort(byStack);
  return index;
}

const NO_HABITS: readonly Habit[] = [];

/** Largest stackOrder among the non-retired children of `ref` (0 when it has none). */
export function maxStackOrder(data: AppData, ref: AnchorRef, exclude: ReadonlySet<Id> = new Set()): number {
  return childrenOf(data, ref)
    .filter((h) => !exclude.has(h.id))
    .reduce((m, h) => Math.max(m, h.stackOrder), 0);
}

export interface DayStack {
  entry: ScorecardEntry;
  /** Non-retired habits under the entry, depth-first: each habit is followed by the habits chained after it. */
  habits: Habit[];
}

/** The sequence of the day view (SPEC §8.8 rule 1): active entries in order, each with its stack. */
export function dayStacks(data: AppData): DayStack[] {
  const index = childrenIndex(data);
  const kidsOf = (ref: AnchorRef) => index.get(refKey(ref)) ?? NO_HABITS;
  // A guard only: a habit sits in its anchor's list alone, so the walk meets it at most once anyway.
  const seen = new Set<Id>();
  return sortedEntries(data.entries).map((entry) => {
    const habits: Habit[] = [];
    // Depth-first with an explicit stack of sibling lists, so a chain thousands deep cannot overflow
    // the call stack: each habit is followed by the habits chained after it, then by its next sibling.
    const stack: { kids: readonly Habit[]; next: number }[] = [
      { kids: kidsOf({ type: 'entry', id: entry.id }), next: 0 },
    ];
    for (let top = stack.at(-1); top; top = stack.at(-1)) {
      const h = top.kids[top.next++];
      if (!h) {
        stack.pop();
        continue;
      }
      if (seen.has(h.id)) continue;
      seen.add(h.id);
      habits.push(h);
      stack.push({ kids: kidsOf({ type: 'habit', id: h.id }), next: 0 });
    }
    return { entry, habits };
  });
}

interface ScoreInput {
  label: string;
  kind: 'action' | 'event' | 'habit';
  schedule: Schedule;
  location?: string;
  rating?: Rating | null;
  rushed: boolean;
}

/** SPEC §8.7 scoring table. `draft` adds the location and natural-pair terms. */
function score(c: ScoreInput, draft?: { location?: string; behavior?: string }): { score: number; reasons: CandidateReason[] } {
  const reasons: CandidateReason[] = [];
  let points = 0;
  const add = (reason: CandidateReason, delta: number) => {
    reasons.push(reason);
    points += delta;
  };
  if (scheduleDays(c.schedule).size === 7) add('daily', 3);
  if (draft && samePlace(c.location, draft.location)) add('sameLocation', 2);
  if (draft?.behavior && naturalPair(c.label, draft.behavior)) add('naturalPair', 1);
  if (c.kind === 'event') add('event', 1);
  if (c.rating === '+') add('ratedPlus', 0);
  if (c.rushed) add('oftenRushed', -3);
  if (c.rating === '-') add('ratedMinus', -2);
  if (isVagueAnchor(c.label)) add('vague', -5);
  return { score: points, reasons };
}

function entryCandidate(e: ScorecardEntry, draft?: HabitDraft): Candidate {
  const ref: AnchorRef = { type: 'entry', id: e.id };
  const rushed = !!e.oftenRushed || (!!draft?.anchorRushed && sameRef(draft.anchor, ref));
  const location = e.location?.trim() || undefined;
  const s = score({ label: e.label, kind: e.kind, schedule: e.schedule, location, rating: e.rating, rushed }, draft);
  return {
    ref,
    label: e.label,
    kind: e.kind,
    ...(e.timeMin === undefined ? {} : { timeMin: e.timeMin }),
    ...(location ? { location } : {}),
    schedule: e.schedule,
    score: s.score,
    reasons: s.reasons,
    gap: [],
  };
}

function habitCandidate(
  data: AppData,
  h: Habit,
  draft: HabitDraft,
  today: DateKey,
  endOf: (ref: AnchorRef) => Minute | undefined,
): { c: Candidate; ok: boolean } {
  const ref: AnchorRef = { type: 'habit', id: h.id };
  const label = currentLevel(h, today).text;
  const schedule = scheduleOn(h, today);
  const rushed = !!draft.anchorRushed && sameRef(draft.anchor, ref);
  const s = score({ label, kind: 'habit', schedule, location: h.location, rushed }, draft);
  const timeMin = h.timeMin ?? endOf(h.anchor);
  const { ok, done, needed, window, considered } = canAnchor(
    h,
    data.checkIns,
    today,
    data.settings.anchorThreshold,
    data.settings.backfillDays,
  );
  const c: Candidate = {
    ref,
    label,
    kind: 'habit',
    ...(timeMin === undefined ? {} : { timeMin }),
    location: h.location,
    schedule,
    score: s.score,
    reasons: s.reasons,
    gap: [],
    // A young habit is counted over the times it has had, so the copy never implies misses.
    consistency: { done, needed, window: Math.min(window, considered), full: considered >= window },
  };
  return { c, ok };
}

const byScore = (a: Candidate, b: Candidate) => b.score - a.score;

/** Buckets and ranks everything a draft can attach to. Rows within each bucket follow the day order;
 *  `ranked` is then sorted by score (stable, so ties keep the day order). */
export function anchorCandidates(
  data: AppData,
  draft: HabitDraft,
  today: DateKey,
): { ranked: Candidate[]; needsOverride: Candidate[]; unavailable: Candidate[] } {
  const habitSchedule = draft.schedule ?? DAILY;
  const moving = draft.mode === 'reanchor' ? draft.reanchorHabitId : undefined;
  const ranked: Candidate[] = [];
  const needsOverride: Candidate[] = [];
  const unavailable: Candidate[] = [];
  const endOf = anchorEnds(data);

  const place = (c: Candidate) => {
    const { ok, gap } = covers(c.schedule, habitSchedule);
    if (ok) ranked.push(c);
    else needsOverride.push({ ...c, gap, reasons: [...c.reasons, 'frequencyGap'] });
  };

  for (const { entry, habits } of dayStacks(data)) {
    if (entry.role === 'sleep') {
      unavailable.push({ ...entryCandidate(entry), score: 0, reasons: ['sleep'] });
    } else if (livePlanFor(data, entry.id)) {
      unavailable.push({ ...entryCandidate(entry), score: 0, reasons: ['breakPlan'] });
    } else {
      place(entryCandidate(entry, draft));
    }
    for (const h of habits) {
      if (h.lifecycle !== 'active') continue;
      if (moving && wouldCycle(data, moving, { type: 'habit', id: h.id })) continue;
      const { c, ok } = habitCandidate(data, h, draft, today, endOf);
      if (ok) place(c);
      else unavailable.push({ ...c, reasons: [...c.reasons, 'notConsistent'] });
    }
  }
  ranked.sort(byScore);
  return { ranked, needsOverride, unavailable };
}

/** The entries a first habit may go after, in day order: no sleep, no rating '−', nothing vague and no
 *  entry with a live break plan (whatever its rating now); daily ones, or those covering the weekdays
 *  when fewer than n are daily. */
function firstHabitPool(data: AppData, n: number): ScorecardEntry[] {
  const usable = sortedEntries(data.entries).filter(
    (e) => e.role !== 'sleep' && e.rating !== '-' && !isVagueAnchor(e.label) && !livePlanFor(data, e.id),
  );
  const daily = usable.filter((e) => scheduleDays(e.schedule).size === 7);
  return daily.length >= n ? daily : usable.filter((e) => covers(e.schedule, WEEKDAYS).ok);
}

/** Entries only, from firstHabitPool; same score without the location/pair terms. */
export function rankFirstHabitAnchors(data: AppData, _today: DateKey, n = 3): Candidate[] {
  return firstHabitPool(data, n)
    .map((e) => entryCandidate(e))
    .sort(byScore)
    .slice(0, n);
}

interface PoolPick {
  entry: ScorecardEntry;
  c: Candidate;
  part: DayPart;
  /** Day order. */
  at: number;
}

/** Equal scores go to an entry rated '+', then one with a time of its own, then anything but the wake
 *  bookend (every day has one; a line the user told says more), then the earlier one. */
const byFirstHabit = (a: PoolPick, b: PoolPick) =>
  b.c.score - a.c.score ||
  Number(b.entry.rating === '+') - Number(a.entry.rating === '+') ||
  Number(b.entry.timeMin !== undefined) - Number(a.entry.timeMin !== undefined) ||
  Number(a.entry.role === 'wake') - Number(b.entry.role === 'wake') ||
  a.at - b.at;

/** The first-habit suggestions spread over the day (SPEC §8.7, §4 O5): the best entry of each part of
 *  the day (dayPartAt), the best of what is left when a part has none, so `top` holds min(n, pool)
 *  entries. An entry without a time takes the part of the nearest timed entry above it, else morning.
 *  `top` and `rest` (the other pool entries) are both in day order. */
export function spreadFirstHabitAnchors(data: AppData, n = 3): { top: Candidate[]; rest: Candidate[] } {
  const partOf = new Map<Id, DayPart>();
  let lastTime: Minute | undefined;
  for (const e of sortedEntries(data.entries)) {
    lastTime = e.timeMin ?? lastTime;
    partOf.set(e.id, lastTime === undefined ? 'morning' : dayPartAt(lastTime, data.settings.dayStartMin));
  }
  const pool: PoolPick[] = firstHabitPool(data, n).map((entry, at) => ({
    entry,
    c: entryCandidate(entry),
    part: partOf.get(entry.id) ?? 'morning',
    at,
  }));
  const best = [...pool].sort(byFirstHabit);
  // The first of each part in `best` is that part's winner; with more parts than n the best winners stay.
  const winners = DAY_PARTS.flatMap((part) => best.find((p) => p.part === part) ?? []).sort(byFirstHabit);
  const picked = new Set(winners.slice(0, n));
  for (const p of best) {
    if (picked.size >= n) break;
    picked.add(p);
  }
  return {
    top: pool.filter((p) => picked.has(p)).map((p) => p.c),
    rest: pool.filter((p) => !picked.has(p)).map((p) => p.c),
  };
}

/** Walk the anchor chain upward from `anchor`; true if `habitId` is reached. A chain that already
 *  loops (corrupted data) also counts as a cycle, so nothing new is attached to it. */
export function wouldCycle(data: AppData, habitId: Id, anchor: AnchorRef): boolean {
  let cur = anchor;
  const seen = new Set<Id>();
  while (cur.type === 'habit') {
    if (cur.id === habitId || seen.has(cur.id)) return true;
    seen.add(cur.id);
    const h = data.habits[cur.id];
    if (!h) return false;
    cur = h.anchor;
  }
  return false;
}

/** Last habit in depth-first order of the chain under `ref`. `excludeHabitId` and everything stacked
 *  on it are ignored (the habit being re-anchored cannot become its own anchor). */
export function stackTail(data: AppData, ref: AnchorRef, excludeHabitId?: Id): Habit | undefined {
  const index = childrenIndex(data);
  let tail: Habit | undefined;
  let cur = ref;
  const seen = new Set<Id>();
  for (;;) {
    const last = (index.get(refKey(cur)) ?? NO_HABITS).findLast((h) => h.id !== excludeHabitId && !seen.has(h.id));
    if (!last) return tail;
    seen.add(last.id);
    tail = last;
    cur = { type: 'habit', id: last.id };
  }
}

/** Root entry plus the habits from the root down to habitId (inclusive). */
export function stackChain(data: AppData, habitId: Id): { root?: ScorecardEntry; habits: Habit[] } {
  const habits: Habit[] = [];
  const seen = new Set<Id>();
  let h = data.habits[habitId];
  while (h && !seen.has(h.id)) {
    seen.add(h.id);
    habits.unshift(h);
    if (h.anchor.type === 'entry') {
      const root = data.entries[h.anchor.id];
      return root ? { root, habits } : { habits };
    }
    h = data.habits[h.anchor.id];
  }
  return { habits };
}

/** Previous active entry in order, walking upward past entries with a live break plan (the wake
 *  entry if none is left). */
export function suggestReanchor(data: AppData, entryId: Id): AnchorRef {
  const list = sortedEntries(data.entries);
  const i = list.findIndex((e) => e.id === entryId);
  const open = (e: ScorecardEntry) => e.id !== entryId && !livePlanFor(data, e.id);
  const above = i > 0 ? list.slice(0, i).findLast(open) : undefined;
  const target = above ?? wakeEntry(data.entries) ?? list.find(open) ?? list.find((e) => e.id !== entryId);
  return { type: 'entry', id: target?.id ?? entryId };
}

/** frequencyGap / anchorPaused / locationDiffers for an existing habit on `today`. */
export function issuesFor(data: AppData, h: Habit, today: DateKey): AnchorIssue[] {
  const issues: AnchorIssue[] = [];
  const { ok, gap } = covers(anchorScheduleOn(data, h.anchor, today), scheduleOn(h, today));
  if (!ok) issues.push({ code: 'frequencyGap', days: gap });
  if (h.anchor.type === 'habit') {
    const a = data.habits[h.anchor.id];
    if (a && (a.lifecycle === 'paused' || isPaused(a, today))) issues.push({ code: 'anchorPaused' });
  }
  const loc = anchorLocation(data, h.anchor);
  if (loc && !samePlace(loc, h.location)) issues.push({ code: 'locationDiffers', anchorLocation: loc });
  return issues;
}

/** Throws unless `anchor` may carry habits: an active entry other than the sleep bookend and without
 *  a live break plan, or an active habit passing canAnchor. `movingIds` are habits about to be
 *  attached, which must not end up anchored to themselves or to anything stacked on them. */
export function assertAnchorTarget(data: AppData, anchor: AnchorRef, today: DateKey, movingIds: readonly Id[] = []): void {
  if (anchor.type === 'entry') {
    const e = data.entries[anchor.id];
    if (!e || e.archivedAt) throw new DomainError('NOT_FOUND', { anchor });
    if (e.role === 'sleep') throw new DomainError('ANCHOR_NOT_ELIGIBLE', { anchor, reason: 'sleep' });
    if (livePlanFor(data, e.id)) throw new DomainError('ANCHOR_NOT_ELIGIBLE', { anchor, reason: 'breakPlan' });
    return;
  }
  const h = data.habits[anchor.id];
  if (!h || h.lifecycle === 'retired') throw new DomainError('NOT_FOUND', { anchor });
  if (movingIds.some((id) => wouldCycle(data, id, anchor))) throw new DomainError('ANCHOR_CYCLE', { anchor });
  const root = chainRoot(data, anchor);
  if (!root || root.archivedAt) throw new DomainError('ANCHOR_NOT_ELIGIBLE', { anchor, reason: 'orphan' });
  const { ok } = canAnchor(h, data.checkIns, today, data.settings.anchorThreshold, data.settings.backfillDays);
  if (!ok) throw new DomainError('ANCHOR_NOT_ELIGIBLE', { anchor, reason: 'notConsistent' });
}
