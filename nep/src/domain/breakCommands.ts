import {
  AVOID_DAILY_CAP,
  avoidedOn,
  canStartPlan,
  FIRST_REVIEW_DAYS,
  latestSlip,
  NEXT_REVIEW_DAYS,
  reviewDue,
  SNOOZE_REVIEW_DAYS,
  usedLevers,
} from './breakPlan';
import { DomainError } from './errors';
import { sameText } from './text';
import { storedText } from './textLimit';
import { addDays, isDateKey } from './time';
import type {
  AppData,
  BreakDraft,
  BreakFeeling,
  BreakLever,
  BreakNeed,
  BreakPlan,
  Command,
  DateKey,
  Id,
  ISODateTime,
  PlanEvent,
  PlanReview,
  PlanTask,
  PlanTaskLever,
  ScorecardEntry,
} from './types';

// Break-plan commands, SPEC §13.6 "Commands" (rules, errors, undo labels). Re-exported from commands.ts.
// Shape (data, input, ctx) => AppData; no rev bump; a no-op returns data unchanged. Every command on an
// ended plan throws PLAN_NOT_ACTIVE: an ended plan is history and never changes.
// Error details: NOT_FOUND { planId } / { planId, taskId } / { entryId }; PLAN_NOT_ACTIVE { planId };
// PLAN_NOT_ELIGIBLE { reason, planId? }; INVALID_INPUT { reason } for the rule violations the UI shows
// ('empty', 'duplicate', 'lastTask', 'dailyCap', 'unusedLever'), otherwise the offending field.

const FEELINGS: readonly BreakFeeling[] = ['tired', 'bored', 'stressed', 'anxious', 'lonely', 'neutral'];
const NEEDS: readonly BreakNeed[] = ['stress', 'rest', 'entertainment', 'connection', 'avoidance', 'other'];
const LEVERS: readonly BreakLever[] = ['hide', 'attract', 'block', 'contract'];
const CUE_ANSWERS: readonly NonNullable<PlanReview['cue']>[] = ['present', 'less', 'gone'];
const STATEMENT_KINDS: readonly NonNullable<BreakPlan['statement']>['kind'][] = ['iAm', 'iAmNot'];

const invalid = (detail: unknown): DomainError => new DomainError('INVALID_INPUT', detail);

// ----- reading and writing plans -----

function planOf(data: AppData, planId: Id): BreakPlan {
  const p = data.breakPlans[planId];
  if (!p) throw new DomainError('NOT_FOUND', { planId });
  return p;
}

function activePlan(data: AppData, planId: Id): BreakPlan {
  const p = planOf(data, planId);
  if (p.status !== 'active') throw new DomainError('PLAN_NOT_ACTIVE', { planId });
  return p;
}

const putPlans = (data: AppData, plans: readonly BreakPlan[]): AppData => ({
  ...data,
  breakPlans: { ...data.breakPlans, ...Object.fromEntries(plans.map((p) => [p.id, p])) },
});

/** The plan as ended at `now`: status ended, endedAt set, reviewOn removed. Used by endBreakPlan and by
 *  archiveEntry, which ends the entry's live plan in the same command. */
export function endedPlan(plan: BreakPlan, now: ISODateTime): BreakPlan {
  const next: BreakPlan = { ...plan, status: 'ended', endedAt: now, updatedAt: now };
  delete next.reviewOn;
  return next;
}

/** The plan with its two-slips check acked: slipCheckAckOn = the latest slip, not the calendar day, so a
 *  slip logged after the ack (even later the same day) brings the check back. Unchanged without a slip.
 *  Used by ackSlipCheck and by createHabitFromDraft, where linking the replacement the check offers
 *  answers it. */
export function slipCheckAcked(plan: BreakPlan, today: DateKey): BreakPlan {
  const last = latestSlip(plan, today);
  return last === undefined ? plan : { ...plan, slipCheckAckOn: last };
}

/** Writes `next` (stamped updatedAt = now), or returns `data` itself when it equals `plan`, so a no-op
 *  records no revision. */
function commit(data: AppData, plan: BreakPlan, next: BreakPlan, now: ISODateTime): AppData {
  return samePlan(plan, next) ? data : putPlans(data, [{ ...next, updatedAt: now }]);
}

/** Deep equality over JSON-like values; keys holding undefined count as absent. */
function sameValue(a: unknown, b: unknown): boolean {
  if (a === b) return true;
  if (typeof a !== 'object' || typeof b !== 'object' || a === null || b === null) return false;
  if (Array.isArray(a) !== Array.isArray(b)) return false;
  const ra = a as Record<string, unknown>;
  const rb = b as Record<string, unknown>;
  const ka = Object.keys(ra).filter((k) => ra[k] !== undefined);
  const kb = Object.keys(rb).filter((k) => rb[k] !== undefined);
  return ka.length === kb.length && ka.every((k) => sameValue(ra[k], rb[k]));
}

const samePlan = (a: BreakPlan, b: BreakPlan) => sameValue({ ...a, updatedAt: '' }, { ...b, updatedAt: '' });

// ----- field checks -----

/** Text as stored (storedText: trimmed, at most MAX_TEXT code points), or undefined for an empty one
 *  (which clears an optional field). Every plan text goes through here, task texts included. */
function optText(v: unknown, field: string): string | undefined {
  if (v === undefined) return undefined;
  if (typeof v !== 'string') throw invalid({ field });
  return storedText(v) || undefined;
}

function requireFeelings(v: unknown): BreakFeeling[] {
  if (!Array.isArray(v) || !v.every((f) => FEELINGS.includes(f as BreakFeeling))) throw invalid({ feelings: v });
  return [...new Set(v as BreakFeeling[])];
}

function requireNeed(v: unknown): BreakNeed {
  if (!NEEDS.includes(v as BreakNeed)) throw invalid({ need: v });
  return v as BreakNeed;
}

function requireIdentity(data: AppData, identityId: Id): Id {
  const i = data.identities[identityId];
  if (!i || i.archivedAt) throw invalid({ identityId, reason: i ? 'archived' : 'unknown' });
  return i.id;
}

/** Day order, the same tie-breaks as sortedEntries. */
const entryBefore = (a: ScorecardEntry, b: ScorecardEntry) =>
  a.order - b.order || (a.createdAt < b.createdAt ? -1 : a.createdAt > b.createdAt ? 1 : a.id < b.id ? -1 : a.id > b.id ? 1 : 0);

/** The cue entry must be active and earlier in the day than the plan's entry. */
function requireCueEntry(data: AppData, entryId: Id, cueId: Id): Id {
  const cue = data.entries[cueId];
  const entry = data.entries[entryId];
  if (!cue || cue.archivedAt) throw invalid({ precedingEntryId: cueId, reason: cue ? 'archived' : 'unknown' });
  if (!entry || cue.id === entry.id || entryBefore(cue, entry) >= 0) throw invalid({ precedingEntryId: cueId, reason: 'notEarlier' });
  return cue.id;
}

function buildStatement(kind: unknown, text: unknown): BreakPlan['statement'] {
  if (!STATEMENT_KINDS.includes(kind as 'iAm')) throw invalid({ statementKind: kind });
  const t = optText(text, 'statementText');
  return t ? { kind: kind as 'iAm' | 'iAmNot', text: t } : undefined;
}

type TextGroup = Record<string, string | undefined>;

/** Merges a patch of optional texts into `prev`: a key present with undefined or empty text clears that
 *  text, an absent key keeps it. The group is dropped when no text is left. */
function mergeTexts<T extends TextGroup>(prev: T | undefined, patch: T | undefined, keys: readonly (keyof T & string)[]): T | undefined {
  const out: TextGroup = { ...prev };
  for (const k of keys) {
    if (!patch || !(k in patch)) continue;
    const t = optText(patch[k], k);
    if (t) out[k] = t;
    else delete out[k];
  }
  for (const k of Object.keys(out)) if (!keys.includes(k)) delete out[k];
  return Object.keys(out).length > 0 ? (out as T) : undefined;
}

const UNATTRACTIVE = ['reframe', 'pointAndCall'] as const;
const UNSATISFYING = ['partner', 'consequence'] as const;

function setOptional<K extends keyof BreakPlan>(p: BreakPlan, key: K, value: BreakPlan[K] | undefined): void {
  if (value === undefined) delete p[key];
  else p[key] = value;
}

// ----- tasks -----

const allTasks = (p: BreakPlan): PlanTask[] => [...p.invisible, ...p.difficult];

/** Trimmed, non-empty task texts deduplicated with sameText across both lists (hide first). */
function cleanTaskTexts(hide: unknown, block: unknown): { hide: string[]; block: string[] } {
  const seen: string[] = [];
  const clean = (list: unknown, field: string): string[] => {
    if (!Array.isArray(list)) throw invalid({ field });
    const out: string[] = [];
    for (const raw of list) {
      const t = optText(raw, field);
      if (!t || seen.some((s) => sameText(s, t))) continue;
      seen.push(t);
      out.push(t);
    }
    return out;
  };
  return { hide: clean(hide, 'hide'), block: clean(block, 'block') };
}

/** Maps the task with `taskId`; throws NOT_FOUND when neither list has it. */
function patchPlanTask(plan: BreakPlan, taskId: Id, change: (t: PlanTask) => PlanTask): BreakPlan {
  if (!allTasks(plan).some((t) => t.id === taskId)) throw new DomainError('NOT_FOUND', { planId: plan.id, taskId });
  const map = (list: PlanTask[]) => list.map((t) => (t.id === taskId ? change(t) : t));
  return { ...plan, invisible: map(plan.invisible), difficult: map(plan.difficult) };
}

// ----- events -----

/** Inserts after every event with an earlier or equal (date, at), so the list stays ascending. */
function insertEvent(events: readonly PlanEvent[], ev: PlanEvent): PlanEvent[] {
  let i = events.length;
  while (i > 0) {
    const prev = events[i - 1];
    if (!prev || prev.date < ev.date || (prev.date === ev.date && prev.at <= ev.at)) break;
    i--;
  }
  return [...events.slice(0, i), ev, ...events.slice(i)];
}

const isSlipOn = (date: string) => (ev: PlanEvent) => ev.type === 'slip' && ev.date === date;

// ----- commands -----

/** SPEC §13.6. Trims text, drops empty optional groups, builds the statement (none for empty text),
 *  dedupes tasks with sameText across both lists, and gives each task createdAt = now. The plan starts
 *  today with its first review FIRST_REVIEW_DAYS ahead. Ids: the plan's (input.id or newId), then one
 *  per task, hide tasks first. */
export const createBreakPlan: Command<{ draft: BreakDraft; id?: Id }> = (data, { draft, id }, ctx) => {
  const can = canStartPlan(data, draft.entryId);
  if (!can.ok) {
    if (can.reason === 'notFound') throw new DomainError('NOT_FOUND', { entryId: draft.entryId });
    throw new DomainError('PLAN_NOT_ELIGIBLE', { reason: can.reason, ...(can.planId ? { planId: can.planId } : {}) });
  }
  if (id !== undefined && data.breakPlans[id]) throw invalid({ id, reason: 'exists' });
  const texts = cleanTaskTexts(draft.hide, draft.block);
  if (texts.hide.length + texts.block.length === 0) throw new DomainError('PLAN_INCOMPLETE');

  const identityId = draft.identityId === undefined ? undefined : requireIdentity(data, draft.identityId);
  const precedingEntryId =
    draft.precedingEntryId === undefined ? undefined : requireCueEntry(data, draft.entryId, draft.precedingEntryId);
  const feelings = requireFeelings(draft.feelings);
  const need = draft.need === undefined ? undefined : requireNeed(draft.need);
  const needNote = need === 'other' ? optText(draft.needNote, 'needNote') : undefined;
  const people = optText(draft.people, 'people');
  const statement = buildStatement(draft.statementKind, draft.statementText);
  const unattractive = mergeTexts(undefined, draft.unattractive, UNATTRACTIVE);
  const unsatisfying = mergeTexts(undefined, draft.unsatisfying, UNSATISFYING);

  const planId = id ?? ctx.newId();
  if (data.breakPlans[planId]) throw invalid({ id: planId, reason: 'exists' });
  const task = (text: string): PlanTask => ({ id: ctx.newId(), text, createdAt: ctx.now });
  const plan: BreakPlan = {
    id: planId,
    entryId: draft.entryId,
    ...(identityId ? { identityId } : {}),
    ...(statement ? { statement } : {}),
    cue: { ...(precedingEntryId ? { precedingEntryId } : {}), feelings, ...(people ? { people } : {}) },
    ...(need ? { need } : {}),
    ...(needNote ? { needNote } : {}),
    invisible: texts.hide.map(task),
    difficult: texts.block.map(task),
    ...(unattractive ? { unattractive } : {}),
    ...(unsatisfying ? { unsatisfying } : {}),
    events: [],
    reviews: [],
    startDate: ctx.today,
    status: 'active',
    reviewOn: addDays(ctx.today, FIRST_REVIEW_DAYS),
    createdAt: ctx.now,
    updatedAt: ctx.now,
  };
  return putPlans(data, [plan]);
};

export type BreakPlanPatch = Partial<
  Pick<BreakPlan, 'identityId' | 'statement' | 'cue' | 'need' | 'needNote' | 'unattractive' | 'unsatisfying'>
>;

/** A top-level key present with undefined clears that field; empty text clears it; a statement with
 *  empty text clears the statement. `cue`, `unattractive` and `unsatisfying` merge by key the same way
 *  (a key present with undefined or empty text clears it, an absent key keeps it), so a form may send
 *  only the field it edited. `needNote` survives only while need is 'other'. New references get the
 *  create checks; an unchanged identity or cue entry is kept even if it has since been archived. */
export const updateBreakPlan: Command<{ id: Id; patch: BreakPlanPatch }> = (data, { id, patch }, ctx) => {
  const plan = activePlan(data, id);
  const next: BreakPlan = { ...plan, cue: { ...plan.cue } };
  if ('identityId' in patch) {
    const i = patch.identityId;
    setOptional(next, 'identityId', i === undefined || i === plan.identityId ? i : requireIdentity(data, i));
  }
  if ('statement' in patch) {
    setOptional(next, 'statement', patch.statement && buildStatement(patch.statement.kind, patch.statement.text));
  }
  const cue = patch.cue;
  if (cue !== undefined) {
    if ('precedingEntryId' in cue) {
      const c = cue.precedingEntryId;
      const kept = c === undefined || c === plan.cue.precedingEntryId ? c : requireCueEntry(data, plan.entryId, c);
      if (kept === undefined) delete next.cue.precedingEntryId;
      else next.cue.precedingEntryId = kept;
    }
    if (cue.feelings !== undefined) next.cue.feelings = requireFeelings(cue.feelings);
    if ('people' in cue) {
      const people = optText(cue.people, 'people');
      if (people) next.cue.people = people;
      else delete next.cue.people;
    }
  }
  if ('need' in patch) setOptional(next, 'need', patch.need === undefined ? undefined : requireNeed(patch.need));
  if ('needNote' in patch) setOptional(next, 'needNote', optText(patch.needNote, 'needNote'));
  if (next.need !== 'other') delete next.needNote;
  if ('unattractive' in patch) {
    setOptional(next, 'unattractive', patch.unattractive && mergeTexts(plan.unattractive, patch.unattractive, UNATTRACTIVE));
  }
  if ('unsatisfying' in patch) {
    setOptional(next, 'unsatisfying', patch.unsatisfying && mergeTexts(plan.unsatisfying, patch.unsatisfying, UNSATISFYING));
  }
  return commit(data, plan, next, ctx.now);
};

/** Appends to the lever's list. The text must not be empty, or a duplicate (sameText) of any task in
 *  either list. */
export const addPlanTask: Command<{ planId: Id; lever: PlanTaskLever; text: string; id?: Id }> = (data, input, ctx) => {
  const plan = activePlan(data, input.planId);
  if (input.lever !== 'hide' && input.lever !== 'block') throw invalid({ lever: input.lever });
  const text = optText(input.text, 'text');
  if (!text) throw invalid({ reason: 'empty' });
  if (allTasks(plan).some((t) => sameText(t.text, text))) throw invalid({ reason: 'duplicate' });
  const taskId = input.id ?? ctx.newId();
  if (allTasks(plan).some((t) => t.id === taskId)) throw invalid({ taskId, reason: 'exists' });
  const task: PlanTask = { id: taskId, text, createdAt: ctx.now };
  const next =
    input.lever === 'hide' ? { ...plan, invisible: [...plan.invisible, task] } : { ...plan, difficult: [...plan.difficult, task] };
  return putPlans(data, [{ ...next, updatedAt: ctx.now }]);
};

/** Ticking a task that is already done is a no-op. */
export const completePlanTask: Command<{ planId: Id; taskId: Id }> = (data, { planId, taskId }, ctx) => {
  const plan = activePlan(data, planId);
  return commit(data, plan, patchPlanTask(plan, taskId, (t) => (t.doneAt ? t : { ...t, doneAt: ctx.now })), ctx.now);
};

/** Unticking a task that is not done is a no-op. */
export const uncompletePlanTask: Command<{ planId: Id; taskId: Id }> = (data, { planId, taskId }, ctx) => {
  const plan = activePlan(data, planId);
  const next = patchPlanTask(plan, taskId, (t) => {
    if (!t.doneAt) return t;
    const open = { ...t };
    delete open.doneAt;
    return open;
  });
  return commit(data, plan, next, ctx.now);
};

/** At least one task must remain across both lists (INVALID_INPUT { reason: 'lastTask' }). */
export const removePlanTask: Command<{ planId: Id; taskId: Id }> = (data, { planId, taskId }, ctx) => {
  const plan = activePlan(data, planId);
  const tasks = allTasks(plan);
  if (!tasks.some((t) => t.id === taskId)) throw new DomainError('NOT_FOUND', { planId, taskId });
  if (tasks.length <= 1) throw invalid({ reason: 'lastTask' });
  const keep = (list: PlanTask[]) => list.filter((t) => t.id !== taskId);
  return putPlans(data, [{ ...plan, invisible: keep(plan.invisible), difficult: keep(plan.difficult), updatedAt: ctx.now }]);
};

/** Appends { date: today, at: now, type: 'avoided' }. At most AVOID_DAILY_CAP per logical day
 *  (INVALID_INPUT { reason: 'dailyCap' }). Works on days the entry is not scheduled. */
export const logAvoided: Command<{ planId: Id }> = (data, { planId }, ctx) => {
  const plan = activePlan(data, planId);
  if (avoidedOn(plan, ctx.today) >= AVOID_DAILY_CAP) throw invalid({ reason: 'dailyCap' });
  const ev: PlanEvent = { date: ctx.today, at: ctx.now, type: 'avoided' };
  return putPlans(data, [{ ...plan, events: insertEvent(plan.events, ev), updatedAt: ctx.now }]);
};

/** "Ghi nhầm, bỏ 1 lần": removes today's latest avoided event. A no-op when there is none. */
export const unlogAvoided: Command<{ planId: Id }> = (data, { planId }, ctx) => {
  const plan = activePlan(data, planId);
  const i = plan.events.findLastIndex((ev) => ev.type === 'avoided' && ev.date === ctx.today);
  if (i < 0) return data;
  return putPlans(data, [{ ...plan, events: plan.events.filter((_, j) => j !== i), updatedAt: ctx.now }]);
};

/** One slip per logical day. The first call appends { date: today, at: now, type: 'slip' } (with the
 *  note when it has text). A repeat only updates the note: undefined keeps it, empty text clears it.
 *  With `date`, only the note of the slip on that date changes, and a missing slip is a no-op: a slip
 *  dialog bound to its slip never logs a second one when the logical day rolls over while it is open.
 *  Avoided events are never touched. */
export const logSlip: Command<{ planId: Id; cueNote?: string; date?: DateKey }> = (data, { planId, cueNote, date }, ctx) => {
  const plan = activePlan(data, planId);
  if (date !== undefined && !isDateKey(date)) throw invalid({ date });
  const note = optText(cueNote, 'cueNote');
  const i = plan.events.findIndex(isSlipOn(date ?? ctx.today));
  const current = plan.events[i];
  if (!current) {
    if (date !== undefined) return data;
    const ev: PlanEvent = { date: ctx.today, at: ctx.now, type: 'slip', ...(note ? { cueNote: note } : {}) };
    return putPlans(data, [{ ...plan, events: insertEvent(plan.events, ev), updatedAt: ctx.now }]);
  }
  if (cueNote === undefined || current.cueNote === note) return data;
  const edited: PlanEvent = { ...current };
  if (note) edited.cueNote = note;
  else delete edited.cueNote;
  return putPlans(data, [{ ...plan, events: plan.events.map((ev, j) => (j === i ? edited : ev)), updatedAt: ctx.now }]);
};

/** "Bỏ ghi lỡ": removes today's slip. A no-op when there is none. */
export const clearSlip: Command<{ planId: Id }> = (data, { planId }, ctx) => {
  const plan = activePlan(data, planId);
  const isToday = isSlipOn(ctx.today);
  if (!plan.events.some(isToday)) return data;
  return putPlans(data, [{ ...plan, events: plan.events.filter((ev) => !isToday(ev)), updatedAt: ctx.now }]);
};

/** "Để sau" or a lever chosen on the two-slips check: hides the check until the next slip
 *  (slipCheckAcked). A no-op without a slip. */
export const ackSlipCheck: Command<{ planId: Id }> = (data, { planId }, ctx) => {
  const plan = activePlan(data, planId);
  return commit(data, plan, slipCheckAcked(plan, ctx.today), ctx.now);
};

/** Appends { on: today, at: now, helped?, cue? }, replacing a review already recorded today (the
 *  replacement takes the new `at`), and moves the next review NEXT_REVIEW_DAYS ahead. `helped` must be
 *  'unsure' or a lever the plan uses (usedLevers); otherwise INVALID_INPUT { reason: 'unusedLever' }.
 *  Answers are optional. */
export const recordPlanReview: Command<{
  planId: Id;
  helped?: BreakLever | 'unsure';
  cue?: NonNullable<PlanReview['cue']>;
}> = (data, { planId, helped, cue }, ctx) => {
  const plan = activePlan(data, planId);
  if (helped !== undefined && helped !== 'unsure') {
    if (!LEVERS.includes(helped)) throw invalid({ helped });
    if (!usedLevers(plan).includes(helped)) throw invalid({ helped, reason: 'unusedLever' });
  }
  if (cue !== undefined && !CUE_ANSWERS.includes(cue)) throw invalid({ cue });
  const review: PlanReview = { on: ctx.today, at: ctx.now, ...(helped ? { helped } : {}), ...(cue ? { cue } : {}) };
  const others = plan.reviews.filter((r) => r.on !== ctx.today);
  const at = others.findIndex((r) => r.on > ctx.today);
  const reviews = at < 0 ? [...others, review] : [...others.slice(0, at), review, ...others.slice(at)];
  return commit(data, plan, { ...plan, reviews, reviewOn: addDays(ctx.today, NEXT_REVIEW_DAYS) }, ctx.now);
};

/** "Để sau" on the review block: the review comes back SNOOZE_REVIEW_DAYS later. A no-op when the
 *  review is not due. */
export const snoozePlanReview: Command<{ planId: Id }> = (data, { planId }, ctx) => {
  const plan = activePlan(data, planId);
  if (!reviewDue(plan, ctx.today)) return data;
  return commit(data, plan, { ...plan, reviewOn: addDays(ctx.today, SNOOZE_REVIEW_DAYS) }, ctx.now);
};

/** active -> ended: endedAt = now, reviewOn removed. Events, tasks and reviews stay as history. An ended
 *  plan throws PLAN_NOT_ACTIVE, like every plan command. */
export const endBreakPlan: Command<{ id: Id }> = (data, { id }, ctx) =>
  putPlans(data, [endedPlan(activePlan(data, id), ctx.now)]);
