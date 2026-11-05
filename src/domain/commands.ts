import { isEntryIcon } from './activityIcon';
import { withPause } from './away';
import { assertAnchorTarget, chainRoot, childrenOf, maxStackOrder, sameRef, suggestReanchor } from './anchors';
import { endedPlan, slipCheckAcked } from './breakCommands';
import { isLive, slipCheckDue } from './breakPlan';
import { canCommit, draftToHabit, dropStalePrep, nextIdentityOrder, syncLeverTasks } from './draft';
import { DomainError } from './errors';
import { own } from './records';
import { recordScorecardRun } from './reflectCommands';
import { checkInKey, getCheckIn } from './rhythm';
import { normalizeSchedule, sameSchedule, scheduleDays } from './schedule';
import { insertAfter, placeByTime, SLEEP_ORDER, sortedEntries, WAKE_ORDER } from './scorecard';
import { sameText } from './text';
import { storedText } from './textLimit';
import { isDateKey, isLoggable } from './time';
import type {
  AnchorRef,
  AppData,
  BreakPlan,
  CheckIn,
  Command,
  Ctx,
  DateKey,
  DoneSize,
  FourLaws,
  Habit,
  HabitDraft,
  HabitLevel,
  Id,
  Identity,
  ISODateTime,
  Minute,
  OnboardingStep,
  OneTimeTask,
  Progress,
  Rating,
  Schedule,
  ScorecardEntry,
  Settings,
  SkipReason,
  Weekday,
} from './types';

// Every state transition, as a pure (data, input, ctx) => AppData. SPEC §8.11, plus the break-plan
// commands of SPEC §13.6 (breakCommands.ts) and the v1.2 reflection commands of SPEC §14.6
// (reflectCommands.ts), which are re-exported here.
// Commands never mutate their input; they return a new AppData (structural sharing is fine).
// They do NOT bump rev/updatedAt (the store does). They throw DomainError on invalid input.
// Callers that need the id of a created thing pass `id` in the input; otherwise ctx.newId() is used.
// A command that changes nothing returns `data` itself, so the store records no revision.

// ----- shared guards and writers -----

const invalid = (detail: unknown): DomainError => new DomainError('INVALID_INPUT', detail);

const isMinute = (m: unknown): m is Minute => Number.isInteger(m) && (m as number) >= 0 && (m as number) < 1440;

// Every text a command stores goes through storedText: trimmed and at most MAX_TEXT code points, so a
// document the app writes always restores from its own backup unchanged.

function requireText(s: unknown, field: string): string {
  const t = typeof s === 'string' ? storedText(s) : '';
  if (!t) throw invalid({ field });
  return t;
}

/** Stored text, or undefined for an empty one (which clears an optional field). */
const optionalText = (s: string): string | undefined => storedText(s) || undefined;

/** Every lever text as it will be stored; task and entry ids, and a lever left out, are kept as they are. */
function storedLaws(laws: FourLaws): FourLaws {
  const { motive, obvious, attractive: a, easy, satisfying } = laws;
  return {
    ...laws,
    ...(motive === undefined ? {} : { motive: storedText(motive) }),
    ...(obvious ? { obvious: { ...obvious, cue: storedText(obvious.cue) } } : {}),
    ...(a ? { attractive: a.kind === 'bundle' ? { ...a, wanted: storedText(a.wanted) } : { ...a, text: storedText(a.text) } } : {}),
    ...(easy ? { easy: { ...easy, prep: storedText(easy.prep) } } : {}),
    ...(satisfying ? { satisfying: { ...satisfying, reward: storedText(satisfying.reward) } } : {}),
  };
}

/** The draft with every text it stores as it will be stored. draftToHabit trims them again, which
 *  changes nothing, and still finds a field emptied here missing. */
function storedDraft(draft: HabitDraft): HabitDraft {
  const opt = (s: string | undefined) => (s === undefined ? undefined : storedText(s));
  const id = draft.identity;
  return {
    ...draft,
    identity: id && 'statement' in id ? { statement: storedText(id.statement), desiredOutcome: opt(id.desiredOutcome) } : id,
    behavior: opt(draft.behavior),
    twoMinute: opt(draft.twoMinute),
    location: opt(draft.location),
    laws: storedLaws(draft.laws),
  };
}

function requireMinute(m: unknown, field: string): Minute {
  if (!isMinute(m)) throw invalid({ field, value: m });
  return m;
}

const SCHEDULE_KINDS: readonly string[] = ['daily', 'weekdays', 'weekends', 'custom'];
const isWeekday = (d: unknown): d is Weekday => Number.isInteger(d) && (d as number) >= 0 && (d as number) <= 6;

/** Canonical form (all 7 days -> daily, …); an empty or malformed custom schedule is rejected. */
function requireSchedule(s: Schedule): Schedule {
  if (typeof s !== 'object' || s === null || !SCHEDULE_KINDS.includes(s.kind)) throw invalid({ schedule: s });
  const days: unknown = s.kind === 'custom' ? s.days : [...scheduleDays(s)];
  if (!Array.isArray(days) || !days.every(isWeekday)) throw invalid({ schedule: s });
  const normal = normalizeSchedule(days);
  if (!normal) throw invalid({ schedule: s });
  return normal;
}

function activeEntry(data: AppData, id: Id): ScorecardEntry {
  const e = own(data.entries, id);
  if (!e || e.archivedAt) throw new DomainError('NOT_FOUND', { entryId: id });
  return e;
}

function habitOf(data: AppData, id: Id): Habit {
  const h = own(data.habits, id);
  if (!h) throw new DomainError('NOT_FOUND', { habitId: id });
  return h;
}

/** A habit that can still change: retired habits are history. */
function liveHabit(data: AppData, id: Id): Habit {
  const h = habitOf(data, id);
  if (h.lifecycle === 'retired') throw invalid({ habitId: id, reason: 'retired' });
  return h;
}

function identityOf(data: AppData, id: Id): Identity {
  const i = own(data.identities, id);
  if (!i) throw new DomainError('NOT_FOUND', { identityId: id });
  return i;
}

const putEntries = (data: AppData, list: readonly ScorecardEntry[]): AppData => ({
  ...data,
  entries: { ...data.entries, ...Object.fromEntries(list.map((e) => [e.id, e])) },
});

const putHabits = (data: AppData, list: readonly Habit[]): AppData => ({
  ...data,
  habits: { ...data.habits, ...Object.fromEntries(list.map((h) => [h.id, h])) },
});

const putIdentity = (data: AppData, i: Identity): AppData => ({ ...data, identities: { ...data.identities, [i.id]: i } });

const putPlans = (data: AppData, list: readonly BreakPlan[]): AppData => ({
  ...data,
  breakPlans: { ...data.breakPlans, ...Object.fromEntries(list.map((p) => [p.id, p])) },
});

const patchProgress = (data: AppData, patch: Partial<Progress>): AppData => ({
  ...data,
  progress: { ...data.progress, ...patch },
});

/** Re-anchors `movers` after the existing children of `target`, keeping their relative order.
 *  Returns the moved habits only; the caller writes them (putHabits). */
export function appendUnder(data: AppData, target: AnchorRef, movers: readonly Habit[], now: ISODateTime): Habit[] {
  const ids = new Set(movers.map((h) => h.id));
  const base = maxStackOrder(data, target, ids);
  return [...movers]
    .sort((a, b) => a.stackOrder - b.stackOrder || (a.createdAt < b.createdAt ? -1 : a.createdAt > b.createdAt ? 1 : 0))
    .map((h, i) => ({ ...h, anchor: target, stackOrder: base + 1 + i, updatedAt: now }));
}

// ----- scorecard -----

/** Idempotent. "Thức dậy" role wake order 1000, "Đi ngủ" role sleep order 1_000_000, both daily, kind
 *  action. No time unless one is given: O2 asks for both before the day is told (SPEC §4 O2). */
export const createBookends: Command<{ wakeMin?: Minute; sleepMin?: Minute }> = (data, input, ctx) => {
  const active = Object.values(data.entries).filter((e) => !e.archivedAt);
  const make = (role: 'wake' | 'sleep'): ScorecardEntry => {
    const timeMin = role === 'wake' ? input.wakeMin : input.sleepMin;
    return {
      id: ctx.newId(),
      order: role === 'wake' ? WAKE_ORDER : SLEEP_ORDER,
      role,
      label: role === 'wake' ? 'Thức dậy' : 'Đi ngủ',
      kind: 'action',
      ...(timeMin === undefined ? {} : { timeMin: requireMinute(timeMin, `${role}Min`) }),
      schedule: { kind: 'daily' },
      rating: null,
      createdAt: ctx.now,
      updatedAt: ctx.now,
    };
  };
  const missing = (['wake', 'sleep'] as const).filter((role) => !active.some((e) => e.role === role));
  return missing.length === 0 ? data : putEntries(data, missing.map(make));
};

export interface AddEntryInput {
  id?: Id;
  label: string;
  kind?: ScorecardEntry['kind'];
  timeMin?: Minute;
  durationMin?: number;
  location?: string;
  schedule?: Schedule; // default daily
  afterId?: Id; // default: after the last non-sleep entry
}

function requireDuration(d: unknown): number {
  if (typeof d !== 'number' || !Number.isFinite(d) || d < 0 || d >= 1440) throw invalid({ durationMin: d });
  return Math.round(d);
}

function requireKind(k: unknown): ScorecardEntry['kind'] {
  if (k !== 'action' && k !== 'event') throw invalid({ kind: k });
  return k;
}

export const addEntry: Command<AddEntryInput> = (data, input, ctx) => {
  const label = requireText(input.label, 'label');
  if (input.afterId !== undefined) activeEntry(data, input.afterId);
  const id = input.id ?? ctx.newId();
  if (data.entries[id]) throw invalid({ id, reason: 'exists' });
  const { order, entries } = insertAfter(data.entries, input.afterId);
  const location = input.location === undefined ? undefined : optionalText(input.location);
  const entry: ScorecardEntry = {
    id,
    order,
    label,
    kind: input.kind === undefined ? 'action' : requireKind(input.kind),
    ...(input.timeMin === undefined ? {} : { timeMin: requireMinute(input.timeMin, 'timeMin') }),
    ...(input.durationMin === undefined ? {} : { durationMin: requireDuration(input.durationMin) }),
    ...(location ? { location } : {}),
    schedule: input.schedule ? requireSchedule(input.schedule) : { kind: 'daily' },
    rating: null,
    createdAt: ctx.now,
    updatedAt: ctx.now,
  };
  return { ...data, entries: { ...entries, [id]: entry } };
};

export type EntryPatch = Partial<
  Pick<
    ScorecardEntry,
    'label' | 'kind' | 'timeMin' | 'durationMin' | 'location' | 'schedule' | 'rating' | 'ratingNote' | 'oftenRushed' | 'icon'
  >
>;

function requireRating(r: unknown): Rating | null {
  if (r !== null && r !== '+' && r !== '-' && r !== '=') throw invalid({ rating: r });
  return r;
}

/** A key present with value undefined clears that optional field. */
export const updateEntry: Command<{ id: Id; patch: EntryPatch }> = (data, { id, patch }, ctx) => {
  const next: ScorecardEntry = { ...activeEntry(data, id), updatedAt: ctx.now };
  // Required fields: an undefined value leaves them as they are.
  if (patch.label !== undefined) next.label = requireText(patch.label, 'label');
  if (patch.kind !== undefined) next.kind = requireKind(patch.kind);
  if (patch.schedule !== undefined) next.schedule = requireSchedule(patch.schedule);
  if (patch.rating !== undefined) next.rating = requireRating(patch.rating);
  // Optional fields: present-but-undefined (or empty text) clears them.
  if ('timeMin' in patch) {
    if (patch.timeMin === undefined) delete next.timeMin;
    else next.timeMin = requireMinute(patch.timeMin, 'timeMin');
  }
  if ('durationMin' in patch) {
    if (patch.durationMin === undefined) delete next.durationMin;
    else next.durationMin = requireDuration(patch.durationMin);
  }
  if ('location' in patch) {
    const loc = patch.location === undefined ? undefined : optionalText(patch.location);
    if (loc) next.location = loc;
    else delete next.location;
  }
  if ('ratingNote' in patch) {
    const note = patch.ratingNote === undefined ? undefined : optionalText(patch.ratingNote);
    if (note) next.ratingNote = note;
    else delete next.ratingNote;
  }
  if ('oftenRushed' in patch) {
    if (patch.oftenRushed) next.oftenRushed = true;
    else delete next.oftenRushed;
  }
  // Cleared, the row goes back to the icon its label names. Bookends keep the sun and the moon.
  if ('icon' in patch) {
    if (patch.icon === undefined) delete next.icon;
    else if (next.role || !isEntryIcon(patch.icon)) throw invalid({ icon: patch.icon });
    else next.icon = patch.icon;
  }
  return putEntries(data, [next]);
};

/** No-op for bookends; never moves across a bookend. Swaps order with the neighbour, so the
 *  entry's habit stack moves with it (position is derived from the anchor). */
export const moveEntry: Command<{ id: Id; dir: 'up' | 'down' }> = (data, { id, dir }, ctx) => {
  const e = activeEntry(data, id);
  if (e.role) return data;
  const list = sortedEntries(data.entries);
  const i = list.findIndex((x) => x.id === id);
  const other = list[dir === 'up' ? i - 1 : i + 1];
  if (!other || other.role) return data;
  return putEntries(data, [
    { ...e, order: other.order, updatedAt: ctx.now },
    { ...other, order: e.order, updatedAt: ctx.now },
  ]);
};

/** The "Chuyển" answer to the out-of-order prompt: runs placeByTime. */
export const placeEntryByTime: Command<{ id: Id }> = (data, { id }) => {
  const e = activeEntry(data, id);
  if (e.role || e.timeMin === undefined) return data;
  return { ...data, entries: placeByTime(data.entries, id, data.settings.dayStartMin) };
};

/** An undefined note keeps the existing one; an empty note clears it. */
export const rateEntry: Command<{ id: Id; rating: Rating | null; note?: string }> = (data, input, ctx) => {
  const next: ScorecardEntry = { ...activeEntry(data, input.id), rating: requireRating(input.rating), updatedAt: ctx.now };
  if (input.note !== undefined) {
    const note = optionalText(input.note);
    if (note) next.ratingNote = note;
    else delete next.ratingNote;
  }
  return putEntries(data, [next]);
};

/** Throws ANCHOR_HAS_DEPENDENTS when non-retired habits hang off the entry and reanchorTo is absent.
 *  Bookends cannot be archived (INVALID_INPUT). Dependents move after the target's existing children,
 *  keeping their relative order; retired habits stay on the archived entry as history.
 *  Prep lines attached to the entry (laws.easy.attachToEntryId) move too, see movePreps.
 *  The entry's live break plan ends in the same command (SPEC §13.6), so one undo restores both. Plans
 *  that only use the entry as their cue are untouched: cueEntry falls back. */
export const archiveEntry: Command<{ id: Id; reanchorTo?: AnchorRef }> = (data, { id, reanchorTo }, ctx) => {
  const e = activeEntry(data, id);
  if (e.role) throw invalid({ entryId: id, reason: 'bookend' });
  const dependents = childrenOf(data, { type: 'entry', id });
  let next = putEntries(data, [{ ...e, archivedAt: ctx.now, updatedAt: ctx.now }]);
  if (dependents.length > 0) {
    if (!reanchorTo) {
      throw new DomainError('ANCHOR_HAS_DEPENDENTS', { entryId: id, habitIds: dependents.map((h) => h.id) });
    }
    if (reanchorTo.type === 'entry' && reanchorTo.id === id) throw invalid({ reanchorTo, reason: 'same entry' });
    assertAnchorTarget(
      data,
      reanchorTo,
      ctx.today,
      dependents.map((h) => h.id),
    );
    next = putHabits(next, appendUnder(next, reanchorTo, dependents, ctx.now));
  }
  next = movePreps(data, next, id, reanchorTo, ctx);
  const live = Object.values(data.breakPlans).filter((p) => p.entryId === id && isLive(p));
  return live.length === 0 ? next : putPlans(next, live.map((p) => endedPlan(p, ctx.now)));
};

/** "Chuyển" in the dependents block after a plan ends (SPEC §13.4 B1): the entry's direct non-retired
 *  habits move after the existing children of `to`, keeping their order, once assertAnchorTarget accepts
 *  `to` (NOT_FOUND, ANCHOR_NOT_ELIGIBLE, ANCHOR_CYCLE). Habits stacked on them move with them. A no-op
 *  when the entry has no such habits, or when `to` is the entry itself. */
export const moveChildren: Command<{ entryId: Id; to: AnchorRef }> = (data, { entryId, to }, ctx) => {
  const e = activeEntry(data, entryId);
  const children = childrenOf(data, { type: 'entry', id: e.id });
  if (children.length === 0 || sameRef(to, { type: 'entry', id: e.id })) return data;
  assertAnchorTarget(
    data,
    to,
    ctx.today,
    children.map((h) => h.id),
  );
  return putHabits(data, appendUnder(data, to, children, ctx.now));
};

/** After `entryId` was archived (`before` is the data just before), every live habit whose prep hung
 *  off it gets a new prep entry: the re-anchor target when it is an entry, else the entry just before
 *  the archived one (suggestReanchor), whichever first is still earlier in the day than the habit's
 *  own root entry (SPEC §4 W-review "an entry earlier in the day"). With neither, the prep becomes a
 *  one-time task, as when no entry was picked. Nothing is left pointing at the archived entry, so
 *  the prep line never silently disappears and later laws edits are not rejected. */
function movePreps(before: AppData, next: AppData, entryId: Id, reanchorTo: AnchorRef | undefined, ctx: Ctx): AppData {
  const affected = Object.values(next.habits).filter(
    (h) => h.lifecycle !== 'retired' && h.laws.easy?.attachToEntryId === entryId,
  );
  if (affected.length === 0) return next;
  const options = [reanchorTo?.type === 'entry' ? reanchorTo.id : undefined, suggestReanchor(before, entryId).id];
  const moved = affected.map((h): Habit => {
    const root = chainRoot(next, h.anchor);
    const target = options.find((t) => {
      const te = t === undefined || t === entryId ? undefined : next.entries[t];
      return !!te && !te.archivedAt && te.role !== 'sleep' && (!root || te.order < root.order);
    });
    const easy = h.laws.easy;
    if (target !== undefined && easy) {
      return { ...h, laws: { ...h.laws, easy: { ...easy, attachToEntryId: target } }, updatedAt: ctx.now };
    }
    const { laws, tasks } = syncLeverTasks(dropStalePrep(next, h.laws), h, ctx);
    return { ...h, laws, tasks, updatedAt: ctx.now };
  });
  return putHabits(next, moved);
}

export const finishListing: Command<Record<string, never>> = (data, _input, ctx) =>
  patchProgress(data, { listedAt: ctx.now });

/** Sets progress.ratedAt (finished or deferred). */
export const finishRating: Command<Record<string, never>> = (data, _input, ctx) =>
  patchProgress(data, { ratedAt: ctx.now });

const STEPS: readonly OnboardingStep[] = ['welcome', 'list', 'identity', 'rate', 'summary', 'done'];

export const setOnboardingStep: Command<{ step: OnboardingStep }> = (data, { step }) => {
  if (!STEPS.includes(step)) throw invalid({ step });
  return data.progress.onboardingStep === step ? data : patchProgress(data, { onboardingStep: step });
};

/** Leaving O5: onboardingStep 'done' + firstHabitPromptAt (the first time only). The day as just rated
 *  becomes the baseline run (SPEC §14.6) when there is no run yet and the day has a non-bookend entry. */
export const completeOnboarding: Command<Record<string, never>> = (data, _input, ctx) => {
  const next = patchProgress(data, {
    onboardingStep: 'done',
    firstHabitPromptAt: data.progress.firstHabitPromptAt ?? ctx.now,
  });
  const hasDay = Object.values(next.entries).some((e) => !e.archivedAt && !e.role);
  return hasDay && Object.keys(next.scorecardRuns).length === 0 ? recordScorecardRun(next, {}, ctx) : next;
};

// ----- identities -----

/** Without an id, a statement equal to an active identity's updates that identity instead of
 *  creating a duplicate (onboarding may submit the same statements again after "Quay lại").
 *  An undefined desiredOutcome keeps the existing one; an empty one clears it. */
export const upsertIdentity: Command<{ id?: Id; statement: string; desiredOutcome?: string }> = (data, input, ctx) => {
  const statement = requireText(input.statement, 'statement');
  const existing =
    input.id !== undefined
      ? data.identities[input.id]
      : Object.values(data.identities).find((i) => !i.archivedAt && sameText(i.statement, statement));
  const outcome = input.desiredOutcome === undefined ? undefined : optionalText(input.desiredOutcome);

  if (existing) {
    const next: Identity = { ...existing, statement, updatedAt: ctx.now };
    if (input.desiredOutcome !== undefined) {
      if (outcome) next.desiredOutcome = outcome;
      else delete next.desiredOutcome;
    }
    return putIdentity(data, next);
  }
  return putIdentity(data, {
    id: input.id ?? ctx.newId(),
    statement,
    ...(outcome ? { desiredOutcome: outcome } : {}),
    order: nextIdentityOrder(data),
    createdAt: ctx.now,
    updatedAt: ctx.now,
  });
};

/** Throws INVALID_INPUT while the identity has active or paused habits. */
export const archiveIdentity: Command<{ id: Id }> = (data, { id }, ctx) => {
  const ident = identityOf(data, id);
  const live = Object.values(data.habits).filter((h) => h.identityId === id && h.lifecycle !== 'retired');
  if (live.length > 0) throw invalid({ identityId: id, habitIds: live.map((h) => h.id) });
  if (ident.archivedAt) return data;
  return putIdentity(data, { ...ident, archivedAt: ctx.now, updatedAt: ctx.now });
};

export const restoreIdentity: Command<{ id: Id }> = (data, { id }, ctx) => {
  const ident = identityOf(data, id);
  if (!ident.archivedAt) return data;
  const next: Identity = { ...ident, updatedAt: ctx.now };
  delete next.archivedAt;
  return putIdentity(data, next);
};

// ----- habits -----

/** Throws DRAFT_INCOMPLETE unless canCommit(draft). Side effects per SPEC §5 Flow B "Commit side effects".
 *  A replacement habit (draft.breakPlanId naming a live plan) is linked as that plan's
 *  replacementHabitId; a missing or ended plan is ignored (SPEC §13.6). A replacement is one of the ways
 *  the two-slips check offers to adjust, so linking it also acks a due check. The ack waits for the
 *  commit, not the hand-off, because the wizard can still be abandoned. */
export const createHabitFromDraft: Command<{ draft: HabitDraft; id?: Id }> = (data, input, ctx) => {
  const { id } = input;
  const draft = storedDraft(input.draft);
  if (draft.mode !== 'create') throw invalid({ mode: draft.mode });
  if (!canCommit(draft)) throw new DomainError('DRAFT_INCOMPLETE');
  if (id !== undefined && data.habits[id]) throw invalid({ id, reason: 'exists' });
  const { habit, newIdentity, entryPatch } = draftToHabit(draft, data, ctx, id === undefined ? {} : { habitId: id });
  let next = putHabits(data, [habit]);
  if (newIdentity) next = putIdentity(next, newIdentity);
  if (entryPatch) {
    const entry = activeEntry(next, entryPatch.id);
    next = putEntries(next, [{ ...entry, ...entryPatch.patch, updatedAt: ctx.now }]);
  }
  const plan = draft.breakPlanId === undefined ? undefined : next.breakPlans[draft.breakPlanId];
  if (plan && isLive(plan)) {
    const linked: BreakPlan = { ...plan, replacementHabitId: habit.id, updatedAt: ctx.now };
    const due = slipCheckDue(plan, next.entries[plan.entryId], ctx.today);
    next = putPlans(next, [due ? slipCheckAcked(linked, ctx.today) : linked]);
  }
  return next;
};

export type HabitPatch = Partial<Pick<Habit, 'identityId' | 'behavior' | 'location' | 'timeMin' | 'laws' | 'icon'>>;

/** A laws patch replaces habit.laws wholesale; tasks for newly set obvious/easy are created as in draftToHabit.
 *  The prep entry goes through patchPrepEntry.
 *  `timeMin` present with undefined resets the habit to the anchor's time ("Theo việc gắn vào"), and
 *  `icon` present with undefined lets the row follow its text again. */
export const updateHabit: Command<{ id: Id; patch: HabitPatch }> = (data, { id, patch }, ctx) => {
  const next: Habit = { ...liveHabit(data, id), updatedAt: ctx.now };
  if (patch.identityId !== undefined) {
    const ident = identityOf(data, patch.identityId);
    if (ident.archivedAt) throw invalid({ identityId: ident.id, reason: 'archived' });
    next.identityId = ident.id;
  }
  if (patch.behavior !== undefined) next.behavior = requireText(patch.behavior, 'behavior');
  if (patch.location !== undefined) next.location = requireText(patch.location, 'location');
  if ('timeMin' in patch) {
    if (patch.timeMin === undefined) delete next.timeMin;
    else next.timeMin = requireMinute(patch.timeMin, 'timeMin');
  }
  if (patch.laws !== undefined) {
    const { laws, tasks } = syncLeverTasks(patchPrepEntry(data, storedLaws(patch.laws), next.laws), next, ctx);
    next.laws = laws;
    next.tasks = tasks;
  }
  if ('icon' in patch) {
    if (patch.icon === undefined) delete next.icon;
    else if (!isEntryIcon(patch.icon)) throw invalid({ icon: patch.icon });
    else next.icon = patch.icon;
  }
  return putHabits(data, [next]);
};

const isActiveEntry = (data: AppData, id: Id | undefined): id is Id =>
  id !== undefined && !!data.entries[id] && !data.entries[id]?.archivedAt;

/** The prep entry of a laws patch, checked against the stored laws. An unknown new id is INVALID_INPUT.
 *  An entry that is gone is not an error: the caller's copy of the laws predates the delete (an editor
 *  sends the whole laws object back), so the prep stays where archiveEntry moved it, or becomes a
 *  one-time task when it has no live entry. Rejecting it would block every other lever edit. */
function patchPrepEntry(data: AppData, laws: FourLaws, stored: FourLaws): FourLaws {
  const id = laws.easy?.attachToEntryId;
  const storedId = stored.easy?.attachToEntryId;
  if (!laws.easy || id === undefined || isActiveEntry(data, id)) return laws;
  if (id !== storedId && !data.entries[id]) throw invalid({ attachToEntryId: id });
  if (!isActiveEntry(data, storedId)) return dropStalePrep(data, laws);
  return { ...laws, easy: { ...laws.easy, attachToEntryId: storedId } };
}

/** Changes the current level's text without creating a new level. */
export const editCurrentLevel: Command<{ id: Id; text: string }> = (data, { id, text }, ctx) => {
  const h = liveHabit(data, id);
  const t = requireText(text, 'text');
  const levels = h.levels.map((l, i) => (i === h.levels.length - 1 ? { ...l, text: t } : l));
  return putHabits(data, [{ ...h, levels, updatedAt: ctx.now }]);
};

// ----- tracking -----

export interface LogDayInput {
  habitId: Id;
  date: DateKey;
  status: 'done' | 'skipped' | 'missed';
  size?: DoneSize; // default twoMinute
  reason?: SkipReason; // default other
  /** v1.2 (SPEC §14.6): a done log that asked how the level felt writes feelAsked: true. */
  askFeel?: true;
}

const SIZES: readonly DoneSize[] = ['twoMinute', 'more'];
const REASONS: readonly SkipReason[] = ['sick', 'rest', 'travel', 'other'];

function assertLoggable(data: AppData, date: DateKey, today: DateKey): void {
  if (!isDateKey(date) || !isLoggable(date, today, data.settings.backfillDays)) {
    throw new DomainError('DATE_NOT_LOGGABLE', { date, today });
  }
}

/** Throws DATE_NOT_LOGGABLE outside isLoggable(date, today, backfillDays). Allowed on unscheduled days
 *  (bonus vote). Replaces any existing check-in for that day. Done over done keeps the day's feel and
 *  feelAsked (SPEC §14.6); every other replacement drops them with the old check-in. A done log with
 *  askFeel also sets progress.feelAskedOn = today, the one-ask-a-day mark. */
export const logDay: Command<LogDayInput> = (data, input, ctx) => {
  const h = liveHabit(data, input.habitId);
  assertLoggable(data, input.date, ctx.today);
  const base = { habitId: h.id, date: input.date, loggedAt: ctx.now, tzOffsetMin: ctx.tzOffsetMin };
  let checkIn: CheckIn;
  switch (input.status) {
    case 'done': {
      const size = input.size ?? 'twoMinute';
      if (!SIZES.includes(size)) throw invalid({ size });
      const prev = getCheckIn(data.checkIns, h.id, input.date);
      const kept = prev?.status === 'done' ? prev : undefined;
      checkIn = {
        ...base,
        status: 'done',
        size,
        ...(kept?.feel === undefined ? {} : { feel: kept.feel }),
        ...(input.askFeel || kept?.feelAsked ? { feelAsked: true as const } : {}),
      };
      break;
    }
    case 'skipped': {
      const reason = input.reason ?? 'other';
      if (!REASONS.includes(reason)) throw invalid({ reason });
      checkIn = { ...base, status: 'skipped', reason };
      break;
    }
    case 'missed':
      checkIn = { ...base, status: 'missed' };
      break;
    default:
      throw invalid({ status: (input as { status: unknown }).status });
  }
  const next = { ...data, checkIns: { ...data.checkIns, [checkInKey(h.id, input.date)]: checkIn } };
  // On progress, not the check-in: a shrink or level-up clears feelAsked, and the day's ask stays used.
  const asked = input.status === 'done' && input.askFeel && data.progress.feelAskedOn !== ctx.today;
  return asked ? patchProgress(next, { feelAskedOn: ctx.today }) : next;
};

/** "Chưa ghi": removes the day's check-in. Same window as logDay. */
export const clearDay: Command<{ habitId: Id; date: DateKey }> = (data, { habitId, date }, ctx) => {
  habitOf(data, habitId);
  assertLoggable(data, date, ctx.today);
  const key = checkInKey(habitId, date);
  if (!data.checkIns[key]) return data;
  const checkIns = { ...data.checkIns };
  delete checkIns[key];
  return { ...data, checkIns };
};

/** Only for an existing done check-in. The original loggedAt is kept, so the stroke keeps its place. */
export const setSize: Command<{ habitId: Id; date: DateKey; size: DoneSize }> = (data, input, ctx) => {
  assertLoggable(data, input.date, ctx.today);
  const c = getCheckIn(data.checkIns, input.habitId, input.date);
  if (c?.status !== 'done') throw invalid({ habitId: input.habitId, date: input.date, reason: 'not done' });
  if (!SIZES.includes(input.size)) throw invalid({ size: input.size });
  if (c.size === input.size) return data;
  return { ...data, checkIns: { ...data.checkIns, [checkInKey(c.habitId, c.date)]: { ...c, size: input.size } } };
};

// ----- adjusting a habit -----

/** Effective-dated append from `today`. An entry already starting today (or later, for a habit that
 *  starts tomorrow) is replaced in place, so the list stays ascending and its first `from` stays the
 *  start date. */
function appendDated<T extends { from: DateKey }>(list: readonly T[], today: DateKey, make: (from: DateKey, replaced?: T) => T): T[] {
  const last = list.at(-1);
  if (last && last.from >= today) return [...list.slice(0, -1), make(last.from, last)];
  return [...list, make(today)];
}

/** Today's feel was about the old bar: dropping it (and feelAsked) keeps it out of the new level's
 *  advice and lets the next check-off ask again. Same command, so one undo restores both. */
function clearTodayFeel(data: AppData, habitId: Id, today: DateKey): AppData {
  const c = getCheckIn(data.checkIns, habitId, today);
  if (c?.status !== 'done' || (c.feel === undefined && !c.feelAsked)) return data;
  const next = { ...c };
  delete next.feel;
  delete next.feelAsked;
  return { ...data, checkIns: { ...data.checkIns, [checkInKey(habitId, today)]: next } };
}

function appendLevel(reason: 'shrink' | 'upgrade'): Command<{ id: Id; text: string }> {
  return (data, { id, text }, ctx) => {
    const h = liveHabit(data, id);
    const t = requireText(text, 'text');
    // Replacing the first level keeps it the 'start' level.
    const levels = appendDated<HabitLevel>(h.levels, ctx.today, (from, replaced) => ({
      from,
      text: t,
      reason: replaced?.reason === 'start' ? 'start' : reason,
    }));
    return clearTodayFeel(putHabits(data, [{ ...h, levels, updatedAt: ctx.now }]), h.id, ctx.today);
  };
}

/** Append a HabitLevel from today (a same-day repeat replaces the last level), and clear today's feel. */
export const shrinkHabit: Command<{ id: Id; text: string }> = appendLevel('shrink');
export const levelUpHabit: Command<{ id: Id; text: string }> = appendLevel('upgrade');

/** Append Dated<Schedule> from today, replacing a same-day entry. Past days keep their schedule. */
export const changeSchedule: Command<{ id: Id; schedule: Schedule }> = (data, input, ctx) => {
  const h = liveHabit(data, input.id);
  const value = requireSchedule(input.schedule);
  const latest = h.schedules.at(-1);
  if (latest && sameSchedule(latest.value, value)) return data;
  let schedules = appendDated(h.schedules, ctx.today, (from) => ({ from, value }));
  // Changing back on the same day leaves two equal versions in a row: keep the older one.
  const [before, last] = schedules.slice(-2);
  if (schedules.length > 1 && before && last && sameSchedule(before.value, last.value)) schedules = schedules.slice(0, -1);
  return putHabits(data, [{ ...h, schedules, updatedAt: ctx.now }]);
};

/** Rejects cycles (ANCHOR_CYCLE) and habit anchors failing canAnchor (ANCHOR_NOT_ELIGIBLE). Appends after
 *  the target's children; the habits stacked on this one move with it. */
export const reanchorHabit: Command<{ id: Id; anchor: AnchorRef }> = (data, { id, anchor }, ctx) => {
  const h = liveHabit(data, id);
  if (sameRef(h.anchor, anchor)) return data;
  assertAnchorTarget(data, anchor, ctx.today, [h.id]);
  return putHabits(data, appendUnder(data, anchor, [h], ctx.now));
};

export const pauseHabit: Command<{ id: Id }> = (data, { id }, ctx) => {
  const h = liveHabit(data, id);
  if (h.lifecycle === 'paused') return data;
  const last = h.pauses.at(-1);
  // Pausing again on the day it was resumed reopens that pause instead of adding an empty one.
  const pauses =
    last && last.to === ctx.today ? [...h.pauses.slice(0, -1), { from: last.from }] : [...h.pauses, { from: ctx.today }];
  return putHabits(data, [{ ...h, lifecycle: 'paused', pauses, updatedAt: ctx.now }]);
};

export const resumeHabit: Command<{ id: Id }> = (data, { id }, ctx) => {
  const h = liveHabit(data, id);
  if (h.lifecycle !== 'paused') return data;
  // Close the open pause at today (exclusive); a pause opened today covered no day and is dropped.
  const pauses = h.pauses
    .map((p) => (p.to === undefined ? { from: p.from, to: ctx.today } : p))
    .filter((p) => p.to === undefined || p.from < p.to);
  return putHabits(data, [{ ...h, lifecycle: 'active', pauses, updatedAt: ctx.now }]);
};

/** Lifts direct children to the retired habit's own anchor, after its siblings. Check-ins stay, so
 *  its votes are kept. */
export const retireHabit: Command<{ id: Id }> = (data, { id }, ctx) => {
  const h = habitOf(data, id);
  if (h.lifecycle === 'retired') return data;
  const children = childrenOf(data, { type: 'habit', id });
  const next = putHabits(data, [{ ...h, lifecycle: 'retired', retiredAt: ctx.now, updatedAt: ctx.now }]);
  return putHabits(next, appendUnder(next, h.anchor, children, ctx.now));
};

// ----- one-time tasks -----

function patchTask(data: AppData, habitId: Id, taskId: Id, change: (t: OneTimeTask) => OneTimeTask | null, now: ISODateTime): AppData {
  const h = habitOf(data, habitId);
  const task = h.tasks.find((t) => t.id === taskId);
  if (!task) throw new DomainError('NOT_FOUND', { habitId, taskId });
  const changed = change(task);
  if (!changed) return data;
  return putHabits(data, [{ ...h, tasks: h.tasks.map((t) => (t.id === taskId ? changed : t)), updatedAt: now }]);
}

export const addTask: Command<{ habitId: Id; text: string; lever: OneTimeTask['lever']; id?: Id }> = (data, input, ctx) => {
  const h = liveHabit(data, input.habitId);
  if (input.lever !== 'obvious' && input.lever !== 'easy') throw invalid({ lever: input.lever });
  const task: OneTimeTask = {
    id: input.id ?? ctx.newId(),
    text: requireText(input.text, 'text'),
    lever: input.lever,
    createdAt: ctx.now,
  };
  if (h.tasks.some((t) => t.id === task.id)) throw invalid({ taskId: task.id, reason: 'exists' });
  return putHabits(data, [{ ...h, tasks: [...h.tasks, task], updatedAt: ctx.now }]);
};

export const completeTask: Command<{ habitId: Id; taskId: Id }> = (data, { habitId, taskId }, ctx) =>
  patchTask(data, habitId, taskId, (t) => (t.doneAt ? null : { ...t, doneAt: ctx.now }), ctx.now);

export const uncompleteTask: Command<{ habitId: Id; taskId: Id }> = (data, { habitId, taskId }, ctx) =>
  patchTask(
    data,
    habitId,
    taskId,
    (t) => {
      if (!t.doneAt) return null;
      const next = { ...t };
      delete next.doneAt;
      return next;
    },
    ctx.now,
  );

// ----- progress flags -----

/** "Giữ nguyên, hôm nay tôi làm": hides the missed-twice block for today. */
export const ackRhythm: Command<{ habitId: Id }> = (data, { habitId }, ctx) => {
  habitOf(data, habitId);
  return patchProgress(data, { rhythmAck: { ...data.progress.rhythmAck, [habitId]: ctx.today } });
};

export const dismissBackfill: Command<Record<string, never>> = (data, _input, ctx) =>
  patchProgress(data, { backfillDismissedOn: ctx.today });

/** "Tôi đi vắng" (SPEC §4 T1 "Away"): [from, to) becomes a past pause of every habit that is not
 *  retired, from its start date at the earliest. A paused day counts neither as done nor as missed, so
 *  nothing in the stretch is asked about again and the rhythm walks past it. Check-ins are left alone.
 *  A habit paused now gets the part of the stretch before its open pause began. */
export const markAway: Command<{ from: DateKey; to: DateKey }> = (data, { from, to }, ctx) => {
  if (!isDateKey(from) || !isDateKey(to) || from >= to || to > ctx.today) throw invalid({ from, to });
  const changed: Habit[] = [];
  for (const h of Object.values(data.habits)) {
    if (h.lifecycle === 'retired') continue;
    const start = from < h.startDate ? h.startDate : from;
    const open = h.pauses.find((p) => p.to === undefined)?.from;
    const end = open !== undefined && open < to ? open : to;
    if (start >= end) continue;
    changed.push({ ...h, pauses: withPause(h.pauses, start, end), updatedAt: ctx.now });
  }
  return putHabits(data, changed);
};

/** "Ghi từng ngày" on the away card: the per-day card instead, for the rest of today. */
export const declineAway: Command<Record<string, never>> = (data, _input, ctx) =>
  patchProgress(data, { awayDeclinedOn: ctx.today });

/** Either answer to the one-time reminder card on Ngày (SPEC §4 T1 "Reminder card"). */
export const answerReminderAsk: Command<Record<string, never>> = (data, _input, ctx) =>
  patchProgress(data, { reminderAskedOn: ctx.today });

export const dismissBackupReminder: Command<Record<string, never>> = (data, _input, ctx) =>
  patchProgress(data, { backupReminderDismissedOn: ctx.today });

export const markExported: Command<Record<string, never>> = (data, _input, ctx) =>
  patchProgress(data, { lastExportAt: ctx.now });

const isCount = (n: unknown, min = 0): n is number => Number.isInteger(n) && (n as number) >= min;

function validThreshold(t: unknown, withDays: boolean): boolean {
  if (typeof t !== 'object' || t === null) return false;
  const { window, minDone, minDaysOnLevel } = t as Record<string, unknown>;
  return isCount(window, 1) && isCount(minDone) && (minDone as number) <= (window as number) && (!withDays || isCount(minDaysOnLevel));
}

/** Validates every given value; keys with an undefined value are ignored. */
export const updateSettings: Command<Partial<Settings>> = (data, input) => {
  const next: Settings = { ...data.settings };
  const s = input;
  if (s.dayStartMin !== undefined) next.dayStartMin = requireMinute(s.dayStartMin, 'dayStartMin');
  if (s.theme !== undefined) {
    if (!['system', 'light', 'dark'].includes(s.theme)) throw invalid({ theme: s.theme });
    next.theme = s.theme;
  }
  if (s.haptics !== undefined) {
    if (typeof s.haptics !== 'boolean') throw invalid({ haptics: s.haptics });
    next.haptics = s.haptics;
  }
  if (s.reminderMin !== undefined) next.reminderMin = requireMinute(s.reminderMin, 'reminderMin');
  if (s.sound !== undefined) {
    if (typeof s.sound !== 'boolean') throw invalid({ sound: s.sound });
    next.sound = s.sound;
  }
  if (s.skyMotion !== undefined) {
    if (typeof s.skyMotion !== 'boolean') throw invalid({ skyMotion: s.skyMotion });
    next.skyMotion = s.skyMotion;
  }
  if (s.handedness !== undefined) {
    if (s.handedness !== 'right' && s.handedness !== 'left') throw invalid({ handedness: s.handedness });
    next.handedness = s.handedness;
  }
  if (s.backfillDays !== undefined) {
    if (!isCount(s.backfillDays)) throw invalid({ backfillDays: s.backfillDays });
    next.backfillDays = s.backfillDays;
  }
  if (s.anchorThreshold !== undefined) {
    if (!validThreshold(s.anchorThreshold, false)) throw invalid({ anchorThreshold: s.anchorThreshold });
    next.anchorThreshold = { window: s.anchorThreshold.window, minDone: s.anchorThreshold.minDone };
  }
  if (s.upgradeThreshold !== undefined) {
    if (!validThreshold(s.upgradeThreshold, true)) throw invalid({ upgradeThreshold: s.upgradeThreshold });
    next.upgradeThreshold = { ...s.upgradeThreshold };
  }
  return { ...data, settings: next };
};

// Re-exported for callers that build laws patches.
export type { FourLaws };

// v1.2 reflection commands (SPEC §14.6), for the same reason.
export {
  dismissWeeklyReview,
  recordScorecardRun,
  recordWeeklyReview,
  setFeel,
  type DismissWeeklyReviewInput,
  type RecordWeeklyReviewInput,
  type SetFeelInput,
} from './reflectCommands';

// Break-plan commands (SPEC §13.6), so features import every command from one module.
export {
  ackSlipCheck,
  addPlanTask,
  clearSlip,
  completePlanTask,
  createBreakPlan,
  endBreakPlan,
  logAvoided,
  logSlip,
  recordPlanReview,
  removePlanTask,
  snoozePlanReview,
  uncompletePlanTask,
  unlogAvoided,
  updateBreakPlan,
  type BreakPlanPatch,
} from './breakCommands';
