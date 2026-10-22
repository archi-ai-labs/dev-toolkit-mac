import {
  anchorEnd,
  anchorLabel,
  anchorLocation,
  anchorScheduleOn,
  assertAnchorTarget,
  maxStackOrder,
  stackTail,
} from './anchors';
import { isLive, livePlanFor } from './breakPlan';
import { DomainError } from './errors';
import { canAnchor } from './rhythm';
import { covers, currentLevel, DAILY, normalizeSchedule, scheduleDays, scheduleOn } from './schedule';
import { exceedsTwoMinutes, isVagueAnchor, looksLikeOutcome, rewardMayConflict, sameText } from './text';
import { diffDays, startDateFor } from './time';
import type {
  AnchorRef,
  AppData,
  Ctx,
  DateKey,
  DraftMissing,
  DraftWarning,
  FourLaws,
  Habit,
  HabitDraft,
  Id,
  ISODateTime,
  Identity,
  Minute,
  OneTimeTask,
  Schedule,
  ScorecardEntry,
  WizardStep,
} from './types';

// The add-habit wizard's pure logic. SPEC §4 W-* and §8.9.

export const WIZARD_STEPS: readonly WizardStep[] = ['identity', 'behavior', 'tiny', 'anchor', 'review'];

/** The one-at-a-time note shows while the newest habit is younger than this. */
const NUDGE_DAYS = 14;

export interface DraftInit {
  anchor?: AnchorRef;
  identity?: { existingId: Id };
  /** A replacement habit started from a break plan (SPEC §13.4 hand-off). */
  breakPlanId?: Id;
}

const activeIdentities = (data: AppData): Identity[] =>
  Object.values(data.identities)
    .filter((i) => !i.archivedAt)
    .sort((a, b) => a.order - b.order);

const filled = (s: string | undefined): string | undefined => {
  const t = s?.trim();
  return t ? t : undefined;
};

/** The schedule the anchor runs on, for prefilling: an entry's own, or a habit's latest. */
function anchorSchedule(data: AppData, ref: AnchorRef): Schedule {
  if (ref.type === 'entry') return data.entries[ref.id]?.schedule ?? DAILY;
  return data.habits[ref.id]?.schedules.at(-1)?.value ?? DAILY;
}

/** The identity of the plan a replacement habit is started from, when the plan is live and its
 *  identity active. */
function planIdentity(data: AppData, planId: Id | undefined): { existingId: Id } | undefined {
  const plan = planId === undefined ? undefined : data.breakPlans[planId];
  const ident = plan && isLive(plan) && plan.identityId !== undefined ? data.identities[plan.identityId] : undefined;
  return ident && !ident.archivedAt ? { existingId: ident.id } : undefined;
}

/** mode 'create'. Preselects the identity (init, else the identity of the plan named by
 *  init.breakPlanId, else the only active one). Carries init.breakPlanId into the draft. Prefills
 *  schedule from an entry anchor's schedule (else daily) and location from anchorLocation(). */
export function newDraft(data: AppData, init: DraftInit, startedAt: ISODateTime): HabitDraft {
  const active = activeIdentities(data);
  const only = active.length === 1 ? active[0] : undefined;
  const identity = init.identity ?? planIdentity(data, init.breakPlanId) ?? (only ? { existingId: only.id } : undefined);
  const location = init.anchor ? anchorLocation(data, init.anchor) : undefined;
  return {
    mode: 'create',
    ...(init.anchor ? { anchor: init.anchor } : {}),
    ...(identity ? { identity } : {}),
    schedule: init.anchor ? anchorSchedule(data, init.anchor) : DAILY,
    ...(location ? { location } : {}),
    laws: {},
    dismissed: [],
    ...(init.breakPlanId === undefined ? {} : { breakPlanId: init.breakPlanId }),
    startedAt,
  };
}

/** mode 'reanchor', seeded from the habit (anchor, schedule today, location, behavior, twoMinute). */
export function draftForReanchor(data: AppData, habitId: Id, today: DateKey, startedAt: ISODateTime): HabitDraft {
  const h = data.habits[habitId];
  if (!h) throw new DomainError('NOT_FOUND', { habitId });
  return {
    mode: 'reanchor',
    reanchorHabitId: h.id,
    anchor: h.anchor,
    identity: { existingId: h.identityId },
    behavior: h.behavior,
    schedule: scheduleOn(h, today),
    twoMinute: currentLevel(h, today).text,
    location: h.location,
    ...(h.timeMin === undefined ? {} : { timeMin: h.timeMin }),
    laws: {},
    dismissed: [],
    startedAt,
  };
}

/** reanchor -> ['anchor']. create -> all steps, 'identity' omitted when exactly one active identity
 *  exists and draft.identity points at it. */
export function visibleSteps(draft: HabitDraft, data: AppData): WizardStep[] {
  if (draft.mode === 'reanchor') return ['anchor'];
  const active = activeIdentities(data);
  const only = active.length === 1 ? active[0] : undefined;
  const preselected = !!only && !!draft.identity && 'existingId' in draft.identity && draft.identity.existingId === only.id;
  return WIZARD_STEPS.filter((s) => s !== 'identity' || !preselected);
}

function hasIdentity(draft: HabitDraft, data?: AppData): boolean {
  const id = draft.identity;
  if (!id) return false;
  if ('existingId' in id) {
    if (!data) return !!id.existingId;
    const ident = data.identities[id.existingId];
    return !!ident && !ident.archivedAt;
  }
  return !!filled(id.statement);
}

/** The anchor still exists: an active entry, or a habit that has not been retired. */
function anchorResolves(data: AppData, ref: AnchorRef | undefined): boolean {
  if (!ref) return false;
  if (ref.type === 'entry') return !!data.entries[ref.id] && !data.entries[ref.id]?.archivedAt;
  const h = data.habits[ref.id];
  return !!h && h.lifecycle !== 'retired';
}

/** The first missing field the step needs, in the order the step asks for them. */
function missingFor(step: WizardStep, draft: HabitDraft, data: AppData): DraftMissing | undefined {
  // Nothing follows the sleep bookend in the day, so it never counts as a chosen anchor. Nor does an
  // entry with a live break plan (SPEC §13.6), which a saved draft may still point at.
  const entryAnchor = draft.anchor?.type === 'entry' ? data.entries[draft.anchor.id] : undefined;
  const anchorOk =
    anchorResolves(data, draft.anchor) && entryAnchor?.role !== 'sleep' && !(entryAnchor && livePlanFor(data, entryAnchor.id));
  const checks: Record<WizardStep, [DraftMissing, boolean][]> = {
    identity: [['identity', hasIdentity(draft, data)]],
    behavior: [['behavior', !!filled(draft.behavior)]],
    tiny: [['twoMinute', !!filled(draft.twoMinute)]],
    anchor: [
      ['anchor', anchorOk],
      ['location', !!filled(draft.location)],
    ],
    review: [
      ['identity', hasIdentity(draft, data)],
      ['behavior', !!filled(draft.behavior)],
      ['twoMinute', !!filled(draft.twoMinute)],
      ['anchor', anchorOk],
      ['location', !!filled(draft.location)],
    ],
  };
  return checks[step].find(([, ok]) => !ok)?.[0];
}

/** Warnings this step can raise, highest priority first. */
function warningsFor(step: WizardStep, draft: HabitDraft, data: AppData, today: DateKey): DraftWarning[] {
  const out: DraftWarning[] = [];
  switch (step) {
    case 'identity': {
      const id = draft.identity;
      if (id && 'statement' in id && looksLikeOutcome(id.statement)) out.push({ code: 'outcome' });
      break;
    }
    case 'behavior':
      if (draft.behavior && looksLikeOutcome(draft.behavior)) out.push({ code: 'outcome' });
      break;
    case 'tiny':
      if (draft.twoMinute && exceedsTwoMinutes(draft.twoMinute)) out.push({ code: 'exceedsTwoMinutes' });
      break;
    case 'anchor': {
      const anchor = draft.anchor;
      if (!anchor) break;
      const label = anchorLabel(data, anchor, today);
      if (label && isVagueAnchor(label)) out.push({ code: 'vagueAnchor', label });
      const anchorSchedule = anchorScheduleOn(data, anchor, today);
      const { ok, gap } = covers(anchorSchedule, draft.schedule ?? DAILY);
      if (!ok) out.push({ code: 'frequencyGap', days: gap, anchorSchedule });
      const tail = stackTail(data, anchor, draft.reanchorHabitId);
      const { anchorThreshold, backfillDays } = data.settings;
      if (tail && canAnchor(tail, data.checkIns, today, anchorThreshold, backfillDays).ok) {
        out.push({ code: 'chaining', anchorLabel: label, tail });
      }
      break;
    }
    case 'review': {
      const reward = draft.laws.satisfying?.reward;
      const statement = draftStatement(draft, data);
      if (reward && statement && rewardMayConflict(reward, statement)) out.push({ code: 'rewardConflict' });
      break;
    }
  }
  return out;
}

/** missing = the first required field absent for this step; warning = highest-priority warning for
 *  this step whose code is not in draft.dismissed (anchor: vagueAnchor > frequencyGap > chaining). */
export function validateStep(
  step: WizardStep,
  draft: HabitDraft,
  data: AppData,
  today: DateKey,
): { ok: boolean; missing?: DraftMissing; warning?: DraftWarning } {
  const missing = missingFor(step, draft, data);
  const warning = warningsFor(step, draft, data, today).find((w) => !draft.dismissed.includes(w.code));
  return { ok: missing === undefined, ...(missing ? { missing } : {}), ...(warning ? { warning } : {}) };
}

/** identity, behavior, twoMinute, anchor, location and schedule are all present. */
export function canCommit(draft: HabitDraft): boolean {
  return (
    hasIdentity(draft) &&
    !!filled(draft.behavior) &&
    !!filled(draft.twoMinute) &&
    !!draft.anchor &&
    !!filled(draft.location) &&
    !!draft.schedule
  );
}

/** First day of a new habit: tomorrow when today's cue (the anchor's end) has already passed. */
export function draftStartDate(draft: HabitDraft, data: AppData, today: DateKey, nowMin: Minute): DateKey {
  const end = draft.anchor ? anchorEnd(data, draft.anchor) : undefined;
  return startDateFor(end, nowMin, today, data.settings.dayStartMin);
}

/** Trims every lever text and drops the empty ones. */
export function cleanLaws(laws: FourLaws): FourLaws {
  const out: FourLaws = {};
  const motive = filled(laws.motive);
  if (motive) out.motive = motive;
  const cue = filled(laws.obvious?.cue);
  if (cue) out.obvious = { cue, ...(laws.obvious?.taskId ? { taskId: laws.obvious.taskId } : {}) };
  const a = laws.attractive;
  if (a?.kind === 'bundle' && filled(a.wanted)) out.attractive = { kind: 'bundle', wanted: a.wanted.trim() };
  if (a?.kind === 'reframe' && filled(a.text)) out.attractive = { kind: 'reframe', text: a.text.trim() };
  const prep = filled(laws.easy?.prep);
  if (prep) {
    const { attachToEntryId, taskId } = laws.easy ?? {};
    out.easy = { prep, ...(attachToEntryId ? { attachToEntryId } : {}), ...(taskId ? { taskId } : {}) };
  }
  const reward = filled(laws.satisfying?.reward);
  if (reward) out.satisfying = { reward };
  return out;
}

type Lever = OneTimeTask['lever'];

/** The text a lever needs a one-time setup task for: the obvious cue, or an easy prep that is not
 *  attached to an earlier entry as a recurring prep line. */
function taskTextFor(laws: FourLaws, lever: Lever): string | undefined {
  if (lever === 'obvious') return laws.obvious?.cue;
  return laws.easy && !laws.easy.attachToEntryId ? laws.easy.prep : undefined;
}

/** Links obvious/easy levers to their one-time tasks (SPEC §5 Flow B). A lever keeps its task while
 *  the text is unchanged or the task is not done yet (its text follows the edit); otherwise a new task
 *  is created. An unfinished task whose lever went away is removed; finished ones stay as history. */
export function syncLeverTasks(
  next: FourLaws,
  prev: { laws: FourLaws; tasks: readonly OneTimeTask[] },
  ctx: Pick<Ctx, 'now' | 'newId'>,
): { laws: FourLaws; tasks: OneTimeTask[] } {
  const laws = cleanLaws(next);
  let tasks = [...prev.tasks];
  for (const lever of ['obvious', 'easy'] as const) {
    const prevId = prev.laws[lever]?.taskId;
    const wanted = taskTextFor(laws, lever);
    const linkedId = laws[lever]?.taskId ?? prevId;
    const linked = tasks.find((t) => t.id === linkedId);
    let taskId: Id | undefined;
    if (wanted !== undefined) {
      if (linked && (!linked.doneAt || sameText(linked.text, wanted))) {
        taskId = linked.id;
        if (!linked.doneAt && linked.text !== wanted) tasks = tasks.map((t) => (t.id === linked.id ? { ...t, text: wanted } : t));
      } else {
        taskId = ctx.newId();
        tasks.push({ id: taskId, text: wanted, lever, createdAt: ctx.now });
      }
    }
    const dropped = tasks.find((t) => t.id === prevId);
    if (dropped && dropped.id !== taskId && !dropped.doneAt) tasks = tasks.filter((t) => t.id !== dropped.id);
    const slot = laws[lever];
    if (slot) {
      if (taskId) slot.taskId = taskId;
      else delete slot.taskId;
    }
  }
  return { laws, tasks };
}

/** `laws` without an easy.attachToEntryId that no longer names an active entry (the entry was
 *  deleted after it was chosen). Through syncLeverTasks such a prep becomes a one-time task, as if
 *  no entry had been picked (SPEC §4 W-review "Dễ làm"). Returns `laws` itself when nothing is stale. */
export function dropStalePrep(data: AppData, laws: FourLaws): FourLaws {
  const easy = laws.easy;
  const id = easy?.attachToEntryId;
  if (!easy || id === undefined || anchorResolves(data, { type: 'entry', id })) return laws;
  const rest = { ...easy };
  delete rest.attachToEntryId;
  return { ...laws, easy: rest };
}

const isMinute = (m: number) => Number.isInteger(m) && m >= 0 && m < 1440;

/** Builds the habit (startDate via startDateFor, stackOrder after siblings, first level + schedule,
 *  tasks from obvious/easy), the new identity if needed, and the anchor-entry patch (oftenRushed).
 *  A prep attached to an entry that is gone becomes a one-time task (dropStalePrep), never an error.
 *  A typed statement equal to an active identity's reuses that identity instead of splitting votes. */
export function draftToHabit(
  draft: HabitDraft,
  data: AppData,
  ctx: Ctx,
  opts: { habitId?: Id } = {},
): { habit: Habit; newIdentity?: Identity; entryPatch?: { id: Id; patch: Partial<ScorecardEntry> } } {
  const { anchor, identity } = draft;
  const behavior = filled(draft.behavior);
  const twoMinute = filled(draft.twoMinute);
  const location = filled(draft.location);
  const schedule = draft.schedule && normalizeSchedule(scheduleDays(draft.schedule));
  if (!anchor || !identity || !behavior || !twoMinute || !location || !schedule) {
    throw new DomainError('DRAFT_INCOMPLETE', { missing: missingFor('review', draft, data) });
  }
  if (draft.timeMin !== undefined && !isMinute(draft.timeMin)) throw new DomainError('INVALID_INPUT', { timeMin: draft.timeMin });
  assertAnchorTarget(data, anchor, ctx.today);

  let identityId: Id;
  let newIdentity: Identity | undefined;
  if ('existingId' in identity) {
    const existing = data.identities[identity.existingId];
    if (!existing) throw new DomainError('NOT_FOUND', { identityId: identity.existingId });
    if (existing.archivedAt) throw new DomainError('INVALID_INPUT', { identityId: existing.id, reason: 'archived' });
    identityId = existing.id;
  } else {
    const statement = filled(identity.statement);
    if (!statement) throw new DomainError('DRAFT_INCOMPLETE', { missing: 'identity' });
    const same = activeIdentities(data).find((i) => sameText(i.statement, statement));
    if (same) {
      identityId = same.id;
    } else {
      const desiredOutcome = filled(identity.desiredOutcome);
      newIdentity = {
        id: ctx.newId(),
        statement,
        ...(desiredOutcome ? { desiredOutcome } : {}),
        order: nextIdentityOrder(data),
        createdAt: ctx.now,
        updatedAt: ctx.now,
      };
      identityId = newIdentity.id;
    }
  }

  const id = opts.habitId ?? ctx.newId();
  const startDate = draftStartDate(draft, data, ctx.today, ctx.nowMin);
  // A saved draft can outlive the entry its prep was attached to: the prep then becomes a task.
  const { laws, tasks } = syncLeverTasks(dropStalePrep(data, draft.laws), { laws: {}, tasks: [] }, ctx);
  const habit: Habit = {
    id,
    identityId,
    behavior,
    levels: [{ from: startDate, text: twoMinute, reason: 'start' }],
    schedules: [{ from: startDate, value: schedule }],
    startDate,
    anchor,
    stackOrder: maxStackOrder(data, anchor) + 1,
    location,
    ...(draft.timeMin === undefined ? {} : { timeMin: draft.timeMin }),
    laws,
    tasks,
    lifecycle: 'active',
    pauses: [],
    createdAt: ctx.now,
    updatedAt: ctx.now,
  };
  const entryPatch =
    draft.anchorRushed && anchor.type === 'entry' ? { id: anchor.id, patch: { oftenRushed: true } } : undefined;
  return { habit, ...(newIdentity ? { newIdentity } : {}), ...(entryPatch ? { entryPatch } : {}) };
}

/** Order value for a new identity: after every existing one, archived included. */
export function nextIdentityOrder(data: AppData): number {
  return Object.values(data.identities).reduce((m, i) => Math.max(m, i.order), 0) + 1;
}

/** Newest active habit started less than 14 days ago. */
export function oneAtATimeNudge(data: AppData, today: DateKey): { show: boolean; daysAgo: number } {
  let newest: DateKey | undefined;
  for (const h of Object.values(data.habits)) {
    if (h.lifecycle === 'active' && (newest === undefined || h.startDate > newest)) newest = h.startDate;
  }
  if (newest === undefined) return { show: false, daysAgo: 0 };
  const daysAgo = Math.max(0, diffDays(today, newest));
  return daysAgo < NUDGE_DAYS ? { show: true, daysAgo } : { show: false, daysAgo: 0 };
}

/** Statement of the draft's identity (existing or new), if any. */
export function draftStatement(draft: HabitDraft, data: AppData): string | undefined {
  const id = draft.identity;
  if (!id) return undefined;
  if ('existingId' in id) return data.identities[id.existingId]?.statement;
  return filled(id.statement);
}
