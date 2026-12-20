import { own } from './records';
import { scheduleDays } from './schedule';
import { sortedEntries } from './scorecard';
import { keywords } from './text';
import { addDays, diffDays, weekdayOf } from './time';
import type {
  AnchorRef,
  AppData,
  BreakFeeling,
  BreakLever,
  BreakPlan,
  DateKey,
  Id,
  PlanEvent,
  PlanLine,
  PlanReview,
  PlanRow,
  PlanTask,
  PlanTaskLever,
  ScorecardEntry,
  TallyStroke,
} from './types';

// Breaking a bad habit: pure derivations over a BreakPlan. SPEC §13.6 "Derivations".

export const AVOID_DAILY_CAP = 20;
export const FIRST_REVIEW_DAYS = 7;
export const NEXT_REVIEW_DAYS = 28;
export const SNOOZE_REVIEW_DAYS = 7;
export const ROW_WINDOW_DAYS = 28;
export const SHEET_WINDOW_DAYS = 84;
export const SLIP_CHECK_FRESH_DAYS = 7;
export const SLIP_WALK_DAYS = 14;

/** Upper bound for forward day walks (planRecoveries), as in rhythm.ts. */
const MAX_WALK = 3660;

export type PlanTopic = 'phone' | 'video' | 'game' | 'sweets' | 'smoking' | 'drinking' | 'shopping' | 'other';
export type CanStartPlan =
  | { ok: true }
  | { ok: false; reason: 'notFound' | 'bookend' | 'notMinus' | 'hasPlan'; planId?: Id };

const compareText = (a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0);

/** Day order, the same tie-breaks as sortedEntries. */
const entryOrder = (a: ScorecardEntry, b: ScorecardEntry) =>
  a.order - b.order || compareText(a.createdAt, b.createdAt) || compareText(a.id, b.id);

/** Newest createdAt first; id breaks a tie so the pick is stable. */
const newestFirst = (a: BreakPlan, b: BreakPlan) => compareText(b.createdAt, a.createdAt) || compareText(b.id, a.id);

export function isLive(p: BreakPlan): boolean {
  return p.status === 'active';
}

function plansOn(data: AppData, entryId: Id): BreakPlan[] {
  return Object.values(data.breakPlans)
    .filter((p) => p.entryId === entryId)
    .sort(newestFirst);
}

/** Live plan on entryId (newest createdAt if repair missed a duplicate). */
export function livePlanFor(data: AppData, entryId: Id): BreakPlan | undefined {
  return plansOn(data, entryId).find(isLive);
}

/** livePlanFor for every entry at once, in one pass over the plans: asking livePlanFor for each row of
 *  the day rescans every plan per row. Entries without a live plan are absent. */
export function livePlansByEntry(data: AppData): Map<Id, BreakPlan> {
  const out = new Map<Id, BreakPlan>();
  for (const p of Object.values(data.breakPlans)) {
    if (!isLive(p)) continue;
    const kept = out.get(p.entryId);
    // Strictly newer only: on a full tie the stable sort in plansOn keeps the earlier one too.
    if (!kept || newestFirst(p, kept) < 0) out.set(p.entryId, p);
  }
  return out;
}

/** Any status, newest createdAt. */
export function latestPlanFor(data: AppData, entryId: Id): BreakPlan | undefined {
  return plansOn(data, entryId)[0];
}

/** notFound: unknown or archived; bookend: role set; hasPlan: livePlanFor exists; notMinus: rating !== '-'.
 *  hasPlan is checked before the rating, so an entry re-rated while its plan runs still leads to that plan. */
export function canStartPlan(data: AppData, entryId: Id): CanStartPlan {
  const e = own(data.entries, entryId);
  if (!e || e.archivedAt) return { ok: false, reason: 'notFound' };
  if (e.role) return { ok: false, reason: 'bookend' };
  const live = livePlanFor(data, entryId);
  if (live) return { ok: false, reason: 'hasPlan', planId: live.id };
  if (e.rating !== '-') return { ok: false, reason: 'notMinus' };
  return { ok: true };
}

/** Active entries before `e` in day order, nearest last. `e` itself may be archived. */
function activeBefore(data: AppData, e: ScorecardEntry): ScorecardEntry[] {
  return sortedEntries(data.entries).filter((x) => x.id !== e.id && entryOrder(x, e) < 0);
}

/** Active entry `id` when it comes before `e` in day order. */
function activeEarlier(data: AppData, id: Id | undefined, e: ScorecardEntry): ScorecardEntry | undefined {
  const c = id === undefined ? undefined : data.entries[id];
  return c && !c.archivedAt && c.id !== e.id && entryOrder(c, e) < 0 ? c : undefined;
}

/** Previous active entry by order; undefined for the first. */
export function precedingEntry(data: AppData, entryId: Id): ScorecardEntry | undefined {
  const e = data.entries[entryId];
  return e ? activeBefore(data, e).at(-1) : undefined;
}

/** preferredId when it names an active entry earlier than the entry, else precedingEntry; walks upward
 *  past entries with a live plan; never the sleep bookend; undefined when nothing is left. */
export function anchorAbove(data: AppData, entryId: Id, preferredId?: Id): AnchorRef | undefined {
  const e = data.entries[entryId];
  if (!e) return undefined;
  const before = activeBefore(data, e);
  const start = activeEarlier(data, preferredId, e);
  let i = start ? before.findIndex((x) => x.id === start.id) : before.length - 1;
  for (; i >= 0; i--) {
    const c = before[i];
    if (c && c.role !== 'sleep' && !livePlanFor(data, c.id)) return { type: 'entry', id: c.id };
  }
  return undefined;
}

/** plan.cue.precedingEntryId when active and earlier than the plan entry, else precedingEntry.
 *  Handles archive and Lên/Xuống without rewriting the plan. */
export function cueEntry(data: AppData, plan: BreakPlan): ScorecardEntry | undefined {
  const e = data.entries[plan.entryId];
  if (!e) return undefined;
  return activeEarlier(data, plan.cue.precedingEntryId, e) ?? precedingEntry(data, plan.entryId);
}

/** anchorAbove(data, plan.entryId, plan.cue.precedingEntryId). */
export function replacementAnchor(data: AppData, plan: BreakPlan): AnchorRef | undefined {
  return anchorAbove(data, plan.entryId, plan.cue.precedingEntryId);
}

const isAvoided = (ev: PlanEvent) => ev.type === 'avoided';

export function avoidedTotal(plan: BreakPlan): number {
  return plan.events.filter(isAvoided).length;
}

export function avoidedOn(plan: BreakPlan, date: DateKey): number {
  return plan.events.filter((ev) => isAvoided(ev) && ev.date === date).length;
}

/** The events `review` has not seen: every event without a review; with `review.at`, those logged after
 *  it, so an event logged later on the review day goes to the next review; a review stored without `at`
 *  falls back to the days after `review.on`. */
export function afterReview(review: PlanReview | undefined): (ev: PlanEvent) => boolean {
  if (review === undefined) return () => true;
  const { on, at } = review;
  return at === undefined ? (ev) => ev.date > on : (ev) => ev.at > at;
}

/** Avoided events dated <= toInclusive and after `from`: a day (exclusive), or a review (afterReview).
 *  undefined counts from the start. */
export function avoidedBetween(plan: BreakPlan, from: DateKey | PlanReview | undefined, toInclusive: DateKey): number {
  const after = typeof from === 'string' ? (ev: PlanEvent) => ev.date > from : afterReview(from);
  return plan.events.filter((ev) => isAvoided(ev) && after(ev) && ev.date <= toInclusive).length;
}

export function slipOn(plan: BreakPlan, date: DateKey): PlanEvent | undefined {
  return plan.events.find((ev) => ev.type === 'slip' && ev.date === date);
}

/** Avoided events with date in (today − windowDays, today], chronological by (date, at); key `${plan.id}|${at}`.
 *  A repeated timestamp (two events in one millisecond, or an imported copy) gets a `|n` suffix so keys
 *  stay unique. */
export function avoidStrokes(plan: BreakPlan, today: DateKey, windowDays: number): TallyStroke[] {
  const from = addDays(today, -windowDays);
  const seen = new Map<string, number>();
  return plan.events
    .filter((ev) => isAvoided(ev) && ev.date > from && ev.date <= today)
    .sort((a, b) => compareText(a.date, b.date) || compareText(a.at, b.at))
    .map((ev) => {
      const base = `${plan.id}|${ev.at}`;
      const n = seen.get(base) ?? 0;
      seen.set(base, n + 1);
      return { key: n === 0 ? base : `${base}|${n}`, date: ev.date };
    });
}

/** Newest slip date <= today. */
export function latestSlip(plan: BreakPlan, today: DateKey): DateKey | undefined {
  let latest: DateKey | undefined;
  for (const ev of plan.events) {
    if (ev.type === 'slip' && ev.date <= today && (latest === undefined || ev.date > latest)) latest = ev.date;
  }
  return latest;
}

/** entryScheduledOn with the entry's weekdays read once, for walks that ask about many days. undefined
 *  counts every day as scheduled. */
function scheduledOn(entry: ScorecardEntry | undefined): (d: DateKey) => boolean {
  if (entry === undefined) return () => true;
  const days = scheduleDays(entry.schedule);
  return (d) => days.has(weekdayOf(d));
}

/** The plan's events by day, in one pass, for walks that look days up: the first slip of each day (the
 *  one slipOn finds) and whether the day has an avoidance. */
function eventsByDay(plan: BreakPlan): Map<DateKey, { slip?: PlanEvent; avoided: boolean }> {
  const days = new Map<DateKey, { slip?: PlanEvent; avoided: boolean }>();
  for (const ev of plan.events) {
    let day = days.get(ev.date);
    if (!day) days.set(ev.date, (day = { avoided: false }));
    if (ev.type === 'slip') day.slip ??= ev;
    else if (isAvoided(ev)) day.avoided = true;
  }
  return days;
}

/** The slips counted by slipRun, newest first. */
function runSlips(plan: BreakPlan, entry: ScorecardEntry | undefined, today: DateKey): PlanEvent[] {
  const last = latestSlip(plan, today);
  if (last === undefined) return [];
  const days = eventsByDay(plan);
  const scheduled = scheduledOn(entry);
  const out: PlanEvent[] = [];
  for (let i = 0; i < SLIP_WALK_DAYS; i++) {
    const d = addDays(last, -i);
    const day = days.get(d);
    if (day?.slip) out.push(day.slip);
    else if (scheduled(d) || day) break;
  }
  return out;
}

/** SPEC §13.6: walk back from latestSlip at most SLIP_WALK_DAYS days; slip -> +1; a day without a slip
 *  that is scheduled or has any event -> stop; a quiet unscheduled day -> skip. entry undefined counts
 *  every day as scheduled. A scheduled day between two slips breaks the run whatever it holds: the app
 *  does not guess. An avoidance logged on an unscheduled day breaks it too, the same day rule as
 *  planRecoveries, so the check never says "both missed" while the pile counts a recovery. */
export function slipRun(plan: BreakPlan, entry: ScorecardEntry | undefined, today: DateKey): number {
  return runSlips(plan, entry, today).length;
}

/** Non-empty cueNotes of the slips counted by slipRun, newest first. */
export function slipRunNotes(plan: BreakPlan, entry: ScorecardEntry | undefined, today: DateKey): string[] {
  return runSlips(plan, entry, today)
    .map((ev) => ev.cueNote?.trim() ?? '')
    .filter((n) => n !== '');
}

/** isLive && slipRun >= 2 && diffDays(today, latestSlip) <= SLIP_CHECK_FRESH_DAYS && not acked since latestSlip. */
export function slipCheckDue(plan: BreakPlan, entry: ScorecardEntry | undefined, today: DateKey): boolean {
  if (!isLive(plan)) return false;
  const last = latestSlip(plan, today);
  if (last === undefined || diffDays(today, last) > SLIP_CHECK_FRESH_DAYS) return false;
  if (plan.slipCheckAckOn !== undefined && plan.slipCheckAckOn >= last) return false;
  return slipRun(plan, entry, today) >= 2;
}

/** For each slip day s <= today: the first later day (<= today) that is scheduled or has any event counts
 *  when it has an avoided event and no slip. The events are read into one map by day first, so the cost
 *  is the events plus a short walk per slip day (an entry has a day on its schedule every week). */
export function planRecoveries(plan: BreakPlan, entry: ScorecardEntry | undefined, today: DateKey): number {
  const days = eventsByDay(plan);
  const scheduled = scheduledOn(entry);
  let count = 0;
  for (const [s, slipDay] of days) {
    if (!slipDay.slip || s > today) continue;
    for (let d = addDays(s, 1), i = 0; d <= today && i < MAX_WALK; d = addDays(d, 1), i++) {
      const day = days.get(d);
      if (!day && !scheduled(d)) continue;
      if (day?.avoided && !day.slip) count++;
      break;
    }
  }
  return count;
}

/** isLive && reviewOn !== undefined && today >= reviewOn. */
export function reviewDue(plan: BreakPlan, today: DateKey): boolean {
  return isLive(plan) && plan.reviewOn !== undefined && today >= plan.reviewOn;
}

/** Tasks without doneAt: invisible order, then difficult order. */
export function pendingTasks(plan: BreakPlan): { lever: PlanTaskLever; task: PlanTask }[] {
  return [
    ...plan.invisible.filter((t) => !t.doneAt).map((task) => ({ lever: 'hide' as const, task })),
    ...plan.difficult.filter((t) => !t.doneAt).map((task) => ({ lever: 'block' as const, task })),
  ];
}

/** ended -> null; slipCheckDue -> check; else first pending task -> task; else reviewDue -> review; else null. */
export function planLine(plan: BreakPlan, entry: ScorecardEntry | undefined, today: DateKey): PlanLine {
  if (!isLive(plan)) return null;
  if (slipCheckDue(plan, entry, today)) return { kind: 'check' };
  const first = pendingTasks(plan)[0];
  if (first) return { kind: 'task', lever: first.lever, task: first.task };
  if (reviewDue(plan, today)) return { kind: 'review' };
  return null;
}

/** Row data for buildTimeline. */
export function planRow(data: AppData, plan: BreakPlan, today: DateKey): PlanRow {
  const strokes = avoidStrokes(plan, today, ROW_WINDOW_DAYS);
  return {
    planId: plan.id,
    total: avoidedTotal(plan),
    today: avoidedOn(plan, today),
    recent: strokes.length,
    strokes,
    line: planLine(plan, data.entries[plan.entryId], today),
  };
}

const hasText = (s: string | undefined) => (s?.trim() ?? '') !== '';

/** Law order; hide/block by non-empty lists, attract/contract by any text. */
export function usedLevers(plan: BreakPlan): BreakLever[] {
  const used: BreakLever[] = [];
  if (plan.invisible.length > 0) used.push('hide');
  if (hasText(plan.unattractive?.reframe) || hasText(plan.unattractive?.pointAndCall)) used.push('attract');
  if (plan.difficult.length > 0) used.push('block');
  if (hasText(plan.unsatisfying?.partner) || hasText(plan.unsatisfying?.consequence)) used.push('contract');
  return used;
}

// First match wins, in this order (SPEC §13.6).
const TOPIC_PHRASES: readonly [Exclude<PlanTopic, 'other'>, readonly string[]][] = [
  ['phone', ['điện thoại', 'lướt', 'mạng xã hội', 'facebook', 'tiktok', 'zalo', 'instagram', 'reels']],
  ['video', ['youtube', 'phim', 'netflix', 'tivi', 'tv']],
  ['game', ['game', 'chơi game']],
  ['sweets', ['đồ ngọt', 'bánh ngọt', 'kẹo', 'snack', 'ăn vặt', 'trà sữa']],
  ['smoking', ['thuốc lá', 'hút thuốc']],
  ['drinking', ['bia', 'rượu', 'nhậu']],
  ['shopping', ['mua sắm', 'shopee', 'lazada', 'mua online', 'săn sale']],
];
const TOPICS = TOPIC_PHRASES.map(([topic, phrases]) => ({ topic, test: keywords(phrases) }));

/** Topic of an entry label, for task suggestions (keyword table in SPEC §13.6, under the text.ts accent rule). */
export function planTopic(label: string): PlanTopic {
  return TOPICS.find((t) => t.test(label))?.topic ?? 'other';
}

const RECURRING = keywords(['mỗi lần', 'mỗi khi', 'sau mỗi', 'trước mỗi', 'mỗi ngày', 'mỗi tối', 'mỗi sáng']);
const RECURRING_FIRST_WORD = keywords(['không', 'tránh', 'chỉ'], { at: 'start' });

/** A task that has to be remembered every time rather than done once (SPEC §13.6). */
export function looksRecurring(text: string): boolean {
  return RECURRING(text) || RECURRING_FIRST_WORD(text);
}

type ReplacementNeed = Exclude<BreakPlan['need'], 'other' | undefined>;

// When no need was chosen, the first feeling rule that applies names one.
const NEED_FROM_FEELINGS: readonly { feelings: readonly BreakFeeling[]; need: ReplacementNeed }[] = [
  { feelings: ['tired'], need: 'rest' },
  { feelings: ['stressed', 'anxious'], need: 'stress' },
  { feelings: ['lonely'], need: 'connection' },
  { feelings: ['bored'], need: 'entertainment' },
];

/** Need (or, when unset, feelings) -> key into vi.wizard.replacement.chips; undefined when nothing applies
 *  (need 'other', or no feeling that names a need). Returns need keys, not copy: the UI looks the chips up.
 *  Stands in for SPEC §13.6 replacementChips(plan), since domain may not import copy. */
export function replacementNeed(plan: BreakPlan): ReplacementNeed | undefined {
  if (plan.need === 'other') return undefined;
  if (plan.need !== undefined) return plan.need;
  return NEED_FROM_FEELINGS.find((r) => r.feelings.some((f) => plan.cue.feelings.includes(f)))?.need;
}
