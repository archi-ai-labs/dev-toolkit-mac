import { isEntryIcon } from './activityIcon';
import { FIRST_REVIEW_DAYS } from './breakPlan';
import { DomainError } from './errors';
import { migrate } from './migrations';
import { isInheritedName, own } from './records';
import { isMondayKey, reviewNote } from './review';
import { clampText, MAX_TEXT } from './textLimit';
import { addDays, isDateKey } from './time';
import {
  SCHEMA_VERSION,
  type AnchorRef,
  type AppData,
  type BackupFile,
  type BreakFeeling,
  type BreakLever,
  type BreakNeed,
  type BreakPlan,
  type CheckIn,
  type CheckIns,
  type DateKey,
  type Dated,
  type Feel,
  type FourLaws,
  type Habit,
  type HabitLevel,
  type Id,
  type Identity,
  type ISODateTime,
  type OneTimeTask,
  type PlanEvent,
  type PlanReview,
  type PlanTask,
  type Progress,
  type Schedule,
  type ScorecardEntry,
  type ScorecardRun,
  type ScorecardRunEntry,
  type Settings,
  type Weekday,
  type WeeklyReview,
} from './types';

// Hand-written guards. Additive optional fields get defaults here, so they never need a schema bump.
// The validators build a fresh copy from known fields only: unknown keys are dropped and the input
// is never mutated. A wrong shape throws DomainError('INVALID_INPUT', path), e.g. "habits.h1.levels[0].from".

export function defaultSettings(): Settings {
  return {
    dayStartMin: 240,
    theme: 'system',
    haptics: true,
    sound: true,
    skyMotion: true,
    handedness: 'right',
    backfillDays: 7,
    anchorThreshold: { window: 14, minDone: 10 },
    upgradeThreshold: { window: 14, minDone: 12, minDaysOnLevel: 21 },
  };
}

export function defaultProgress(): Progress {
  return { onboardingStep: 'welcome', rhythmAck: {} };
}

// ---------- primitives ----------

type Obj = Record<string, unknown>;

const fail = (path: string): never => {
  throw new DomainError('INVALID_INPUT', path);
};

const isObj = (v: unknown): v is Obj => typeof v === 'object' && v !== null && !Array.isArray(v);

function obj(v: unknown, path: string): Obj {
  return isObj(v) ? v : fail(path);
}

/** JSON drops undefined, and a hand-edited file may say null: both mean "absent" for optional fields. */
const absent = (v: unknown) => v === undefined || v === null;

function str(v: unknown, path: string): string {
  return typeof v === 'string' ? v : fail(path);
}

/** A non-empty string that no plain object already answers to: the whole app reads `data.habits[id]`
 *  as undefined for an id it does not hold, and 'constructor' would find a function there.
 *  This also refuses such a document at launch, not only on import, with no repair. That is accepted:
 *  every id the app makes is a UUID or a fixed seed id ('baseline', 'hb-read'), and no migration
 *  renames one, so only a crafted or hand-edited file imported on an older build can hold one. */
function id(v: unknown, path: string): string {
  return typeof v === 'string' && v.length > 0 && !isInheritedName(v) ? v : fail(path);
}

function num(v: unknown, path: string, opts: { int?: boolean; min?: number; max?: number } = {}): number {
  if (typeof v !== 'number' || !Number.isFinite(v)) return fail(path);
  if (opts.int && !Number.isInteger(v)) return fail(path);
  if (opts.min !== undefined && v < opts.min) return fail(path);
  if (opts.max !== undefined && v > opts.max) return fail(path);
  return v;
}

const minute = (v: unknown, path: string) => num(v, path, { int: true, min: 0, max: 1439 });

function bool(v: unknown, path: string): boolean {
  return typeof v === 'boolean' ? v : fail(path);
}

function oneOf<T extends string | number>(v: unknown, path: string, values: readonly T[]): T {
  return values.includes(v as T) ? (v as T) : fail(path);
}

function dateKey(v: unknown, path: string): string {
  return isDateKey(v) ? v : fail(path);
}

function isoTime(v: unknown, path: string): ISODateTime {
  return typeof v === 'string' && !Number.isNaN(Date.parse(v)) ? v : fail(path);
}

function list<T>(v: unknown, path: string, item: (x: unknown, path: string) => T): T[] {
  if (!Array.isArray(v)) return fail(path);
  return v.map((x, i) => item(x, `${path}[${i}]`));
}

function record<T>(v: unknown, path: string, item: (x: unknown, path: string, key: string) => T): Record<string, T> {
  const o = obj(v, path);
  const out: Record<string, T> = {};
  for (const [k, x] of Object.entries(o)) {
    // Assigning a parsed '__proto__' key would re-parent `out` rather than add an entry.
    if (isInheritedName(k)) fail(`${path}.${k}`);
    out[k] = item(x, `${path}.${k}`, k);
  }
  return out;
}

/** Copies optional fields that are present; `read` validates each one. */
type Readers<T> = { [K in keyof T]?: (v: unknown, path: string) => T[K] };

function optional<T extends object>(o: Obj, path: string, fields: Readers<T>): Partial<T> {
  const out: Partial<T> = {};
  for (const key of Object.keys(fields) as (keyof T & string)[]) {
    const read = fields[key];
    if (read && !absent(o[key])) out[key] = read(o[key], `${path}.${key}`);
  }
  return out;
}

/** The record key must be the item's own id. */
function keyedId(o: Obj, path: string, key: string): string {
  const v = id(o.id, `${path}.id`);
  return v === key ? v : fail(`${path}.id`);
}

// ---------- shared shapes ----------

const WEEKDAYS: readonly Weekday[] = [0, 1, 2, 3, 4, 5, 6];
const RATINGS = ['+', '-', '='] as const;

function schedule(v: unknown, path: string): Schedule {
  const o = obj(v, path);
  const kind = oneOf(o.kind, `${path}.kind`, ['daily', 'weekdays', 'weekends', 'custom'] as const);
  if (kind !== 'custom') return { kind };
  const days = list(o.days, `${path}.days`, (x, p) => oneOf(x, p, WEEKDAYS));
  if (days.length === 0) return fail(`${path}.days`);
  return { kind, days: [...new Set(days)].sort((a, b) => a - b) };
}

function anchorRef(v: unknown, path: string): AnchorRef {
  const o = obj(v, path);
  return { type: oneOf(o.type, `${path}.type`, ['entry', 'habit'] as const), id: id(o.id, `${path}.id`) };
}

function task(v: unknown, path: string): OneTimeTask {
  const o = obj(v, path);
  return {
    id: id(o.id, `${path}.id`),
    text: str(o.text, `${path}.text`),
    lever: oneOf(o.lever, `${path}.lever`, ['obvious', 'easy'] as const),
    ...optional<OneTimeTask>(o, path, { doneAt: isoTime }),
    createdAt: isoTime(o.createdAt, `${path}.createdAt`),
  };
}

const byFrom = <T extends { from: string }>(xs: T[]): T[] =>
  xs.map((x, i) => ({ x, i })).sort((a, b) => (a.x.from < b.x.from ? -1 : a.x.from > b.x.from ? 1 : a.i - b.i)).map((p) => p.x);

// ---------- documents ----------

function settings(v: unknown, path: string): Settings {
  const d = defaultSettings();
  if (absent(v)) return d;
  const o = obj(v, path);
  const at = (k: string) => `${path}.${k}`;
  const count = (x: unknown, p: string) => num(x, p, { int: true, min: 0, max: 3660 });
  const threshold = <T extends Obj>(x: unknown, p: string, def: T): T => {
    if (absent(x)) return def;
    const t = obj(x, p);
    const out: Obj = {};
    for (const k of Object.keys(def)) out[k] = absent(t[k]) ? def[k] : count(t[k], `${p}.${k}`);
    return out as T;
  };
  return {
    dayStartMin: absent(o.dayStartMin) ? d.dayStartMin : minute(o.dayStartMin, at('dayStartMin')),
    theme: absent(o.theme) ? d.theme : oneOf(o.theme, at('theme'), ['system', 'light', 'dark'] as const),
    haptics: absent(o.haptics) ? d.haptics : bool(o.haptics, at('haptics')),
    sound: absent(o.sound) ? d.sound : bool(o.sound, at('sound')),
    skyMotion: absent(o.skyMotion) ? d.skyMotion : bool(o.skyMotion, at('skyMotion')),
    ...optional<Settings>(o, path, { reminderMin: minute }),
    handedness: absent(o.handedness)
      ? d.handedness
      : oneOf(o.handedness, at('handedness'), ['right', 'left'] as const),
    backfillDays: absent(o.backfillDays)
      ? d.backfillDays
      : num(o.backfillDays, at('backfillDays'), { int: true, min: 0, max: 365 }),
    anchorThreshold: threshold(o.anchorThreshold, at('anchorThreshold'), d.anchorThreshold),
    upgradeThreshold: threshold(o.upgradeThreshold, at('upgradeThreshold'), d.upgradeThreshold),
  };
}

function identity(v: unknown, path: string, key: string): Identity {
  const o = obj(v, path);
  return {
    id: keyedId(o, path, key),
    statement: str(o.statement, `${path}.statement`),
    ...optional<Identity>(o, path, { desiredOutcome: str, archivedAt: isoTime }),
    order: num(o.order, `${path}.order`),
    createdAt: isoTime(o.createdAt, `${path}.createdAt`),
    updatedAt: isoTime(o.updatedAt, `${path}.updatedAt`),
  };
}

function entry(v: unknown, path: string, key: string): ScorecardEntry {
  const o = obj(v, path);
  const rating = o.rating === null ? null : oneOf(o.rating, `${path}.rating`, RATINGS);
  return {
    id: keyedId(o, path, key),
    order: num(o.order, `${path}.order`),
    ...optional<ScorecardEntry>(o, path, {
      role: (x, p) => oneOf(x, p, ['wake', 'sleep'] as const),
    }),
    label: str(o.label, `${path}.label`),
    kind: oneOf(o.kind, `${path}.kind`, ['action', 'event'] as const),
    ...optional<ScorecardEntry>(o, path, {
      timeMin: minute,
      durationMin: (x, p) => num(x, p, { min: 0, max: 1440 }),
      location: str,
    }),
    schedule: schedule(o.schedule, `${path}.schedule`),
    rating,
    ...optional<ScorecardEntry>(o, path, {
      ratingNote: str,
      oftenRushed: bool,
      archivedAt: isoTime,
    }),
    // An icon this version does not know (from a newer list) is dropped, not refused: the row goes back
    // to the icon its label names. Bookends never carry one.
    ...(absent(o.role) && isEntryIcon(o.icon) ? { icon: o.icon } : {}),
    createdAt: isoTime(o.createdAt, `${path}.createdAt`),
    updatedAt: isoTime(o.updatedAt, `${path}.updatedAt`),
  };
}

function laws(v: unknown, path: string): FourLaws {
  const o = obj(v, path);
  return optional<FourLaws>(o, path, {
    motive: str,
    obvious: (x, p) => {
      const l = obj(x, p);
      return { cue: str(l.cue, `${p}.cue`), ...optional<{ taskId: string }>(l, p, { taskId: id }) };
    },
    attractive: (x, p) => {
      const l = obj(x, p);
      const kind = oneOf(l.kind, `${p}.kind`, ['bundle', 'reframe'] as const);
      return kind === 'bundle' ? { kind, wanted: str(l.wanted, `${p}.wanted`) } : { kind, text: str(l.text, `${p}.text`) };
    },
    easy: (x, p) => {
      const l = obj(x, p);
      return {
        prep: str(l.prep, `${p}.prep`),
        ...optional<{ attachToEntryId: string; taskId: string }>(l, p, { attachToEntryId: id, taskId: id }),
      };
    },
    satisfying: (x, p) => ({ reward: str(obj(x, p).reward, `${p}.reward`) }),
  });
}

function level(v: unknown, path: string): HabitLevel {
  const o = obj(v, path);
  return {
    from: dateKey(o.from, `${path}.from`),
    text: str(o.text, `${path}.text`),
    reason: oneOf(o.reason, `${path}.reason`, ['start', 'shrink', 'upgrade'] as const),
  };
}

function datedSchedule(v: unknown, path: string): Dated<Schedule> {
  const o = obj(v, path);
  return { from: dateKey(o.from, `${path}.from`), value: schedule(o.value, `${path}.value`) };
}

function nonEmpty<T>(xs: T[], path: string): T[] {
  return xs.length > 0 ? xs : fail(path);
}

function habit(v: unknown, path: string, key: string): Habit {
  const o = obj(v, path);
  return {
    id: keyedId(o, path, key),
    identityId: id(o.identityId, `${path}.identityId`),
    behavior: str(o.behavior, `${path}.behavior`),
    levels: byFrom(nonEmpty(list(o.levels, `${path}.levels`, level), `${path}.levels`)),
    schedules: byFrom(nonEmpty(list(o.schedules, `${path}.schedules`, datedSchedule), `${path}.schedules`)),
    startDate: dateKey(o.startDate, `${path}.startDate`),
    anchor: anchorRef(o.anchor, `${path}.anchor`),
    stackOrder: num(o.stackOrder, `${path}.stackOrder`),
    location: str(o.location, `${path}.location`),
    ...optional<Habit>(o, path, { timeMin: minute }),
    laws: laws(o.laws, `${path}.laws`),
    tasks: list(o.tasks, `${path}.tasks`, task),
    lifecycle: oneOf(o.lifecycle, `${path}.lifecycle`, ['active', 'paused', 'retired'] as const),
    pauses: list(o.pauses, `${path}.pauses`, (x, p) => {
      const pz = obj(x, p);
      return { from: dateKey(pz.from, `${p}.from`), ...optional<{ to: string }>(pz, p, { to: dateKey }) };
    }),
    // As on entries: an icon this version does not know is dropped, and the row follows its text.
    ...(isEntryIcon(o.icon) ? { icon: o.icon } : {}),
    createdAt: isoTime(o.createdAt, `${path}.createdAt`),
    updatedAt: isoTime(o.updatedAt, `${path}.updatedAt`),
    ...optional<Habit>(o, path, { retiredAt: isoTime }),
  };
}

function checkIn(v: unknown, path: string, key: string): CheckIn {
  const o = obj(v, path);
  const base = {
    habitId: id(o.habitId, `${path}.habitId`),
    date: dateKey(o.date, `${path}.date`),
    loggedAt: isoTime(o.loggedAt, `${path}.loggedAt`),
    tzOffsetMin: num(o.tzOffsetMin, `${path}.tzOffsetMin`, { min: -1440, max: 1440 }),
  };
  if (key !== `${base.habitId}|${base.date}`) fail(path);
  const status = oneOf(o.status, `${path}.status`, ['done', 'skipped', 'missed'] as const);
  switch (status) {
    case 'done':
      return {
        ...base,
        status,
        size: oneOf(o.size, `${path}.size`, ['twoMinute', 'more'] as const),
        ...optional<{ feel: Feel }>(o, path, { feel: (x, p) => oneOf(x, p, ['light', 'right', 'heavy'] as const) }),
        // Only `true` means asked; any other value is dropped rather than rejected.
        ...(o.feelAsked === true ? { feelAsked: true as const } : {}),
      };
    case 'skipped':
      return { ...base, status, reason: oneOf(o.reason, `${path}.reason`, ['sick', 'rest', 'travel', 'other'] as const) };
    case 'missed':
      return { ...base, status };
  }
}

// ---------- break plans (SPEC §13.3) ----------

const FEELINGS: readonly BreakFeeling[] = ['tired', 'bored', 'stressed', 'anxious', 'lonely', 'neutral'];
const NEEDS: readonly BreakNeed[] = ['stress', 'rest', 'entertainment', 'connection', 'avoidance', 'other'];
const LEVERS: readonly BreakLever[] = ['hide', 'attract', 'block', 'contract'];

const compareText = (a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0);

/** Stable sort: equal keys keep the order they were stored in. */
const stableSort = <T>(xs: T[], cmp: (a: T, b: T) => number): T[] =>
  xs.map((x, i) => ({ x, i })).sort((a, b) => cmp(a.x, b.x) || a.i - b.i).map((p) => p.x);

function planTask(v: unknown, path: string): PlanTask {
  const o = obj(v, path);
  return {
    id: id(o.id, `${path}.id`),
    text: str(o.text, `${path}.text`),
    ...optional<PlanTask>(o, path, { doneAt: isoTime }),
    createdAt: isoTime(o.createdAt, `${path}.createdAt`),
  };
}

/** A cue note belongs to slips only; on an avoided event it is dropped. */
function planEvent(v: unknown, path: string): PlanEvent {
  const e = obj(v, path);
  const type = oneOf(e.type, `${path}.type`, ['avoided', 'slip'] as const);
  return {
    date: dateKey(e.date, `${path}.date`),
    at: isoTime(e.at, `${path}.at`),
    type,
    ...(type === 'slip' ? optional<{ cueNote: string }>(e, path, { cueNote: str }) : {}),
  };
}

function planReview(v: unknown, path: string): PlanReview {
  const r = obj(v, path);
  return {
    on: dateKey(r.on, `${path}.on`),
    ...optional<PlanReview>(r, path, {
      at: isoTime,
      helped: (x, p) => oneOf(x, p, [...LEVERS, 'unsure'] as const),
      cue: (x, p) => oneOf(x, p, ['present', 'less', 'gone'] as const),
    }),
  };
}

/** Shape only. Cross-record rules (entry, identity, one live plan per entry, status fields) are
 *  repaired afterwards by repairPlans. */
function breakPlan(v: unknown, path: string, key: string): BreakPlan {
  const o = obj(v, path);
  const cue = obj(o.cue, `${path}.cue`);
  const feelings = list(cue.feelings, `${path}.cue.feelings`, (x, p) => oneOf(x, p, FEELINGS));
  const need = absent(o.need) ? undefined : oneOf(o.need, `${path}.need`, NEEDS);
  return {
    id: keyedId(o, path, key),
    entryId: id(o.entryId, `${path}.entryId`),
    ...optional<BreakPlan>(o, path, {
      identityId: id,
      statement: (x, p) => {
        const s = obj(x, p);
        return { kind: oneOf(s.kind, `${p}.kind`, ['iAm', 'iAmNot'] as const), text: str(s.text, `${p}.text`) };
      },
    }),
    cue: {
      ...optional<BreakPlan['cue']>(cue, `${path}.cue`, { precedingEntryId: id, people: str }),
      feelings: [...new Set(feelings)],
    },
    ...(need === undefined ? {} : { need }),
    ...(need === 'other' ? optional<BreakPlan>(o, path, { needNote: str }) : {}),
    invisible: list(o.invisible, `${path}.invisible`, planTask),
    difficult: list(o.difficult, `${path}.difficult`, planTask),
    ...optional<BreakPlan>(o, path, {
      unattractive: (x, p) => optional<NonNullable<BreakPlan['unattractive']>>(obj(x, p), p, { reframe: str, pointAndCall: str }),
      unsatisfying: (x, p) => optional<NonNullable<BreakPlan['unsatisfying']>>(obj(x, p), p, { partner: str, consequence: str }),
      replacementHabitId: id,
    }),
    events: stableSort(list(o.events, `${path}.events`, planEvent), (a, b) => compareText(a.date, b.date) || compareText(a.at, b.at)),
    reviews: absent(o.reviews) ? [] : stableSort(list(o.reviews, `${path}.reviews`, planReview), (a, b) => compareText(a.on, b.on)),
    startDate: dateKey(o.startDate, `${path}.startDate`),
    status: oneOf(o.status, `${path}.status`, ['active', 'ended'] as const),
    ...optional<BreakPlan>(o, path, { reviewOn: dateKey, slipCheckAckOn: dateKey, endedAt: isoTime }),
    createdAt: isoTime(o.createdAt, `${path}.createdAt`),
    updatedAt: isoTime(o.updatedAt, `${path}.updatedAt`),
  };
}

/** startDate + 7, unless that runs past 9999-12-31: the repaired document is stored and read back by
 *  this validator, so a derived date must be a DateKey too. The plan's own start is one. */
function firstReviewOn(startDate: DateKey): DateKey {
  const due = addDays(startDate, FIRST_REVIEW_DAYS);
  return isDateKey(due) ? due : startDate;
}

/** Newest createdAt first, id breaking a tie: the same pick as breakPlan.livePlanFor. */
const newerPlan = (a: BreakPlan, b: BreakPlan) => (compareText(b.createdAt, a.createdAt) || compareText(b.id, a.id)) < 0;

/** SPEC §13.3 repair pass over validated plans. Never fails, except for a plan on an unknown entry
 *  (INVALID_INPUT at breakPlans.{id}.entryId).
 *  - A live plan on an archived entry or a bookend is ended (endedAt = updatedAt, reviewOn removed).
 *  - Of several live plans on one entry, the newest by createdAt stays live; the others are ended.
 *  - ended: endedAt defaults to updatedAt and reviewOn is removed. active: reviewOn defaults to
 *    startDate + 7 (startDate itself when that would pass 9999-12-31) and endedAt is removed.
 *  - An unknown cue.precedingEntryId, identityId or replacementHabitId is dropped. A replacement that is
 *    retired stays: it is history.
 *  Returns fresh plan objects; the input is not mutated. */
export function repairPlans(
  entries: Record<Id, ScorecardEntry>,
  plans: Record<Id, BreakPlan>,
  habits: Record<Id, Habit>,
  identities: Record<Id, Identity>,
): Record<Id, BreakPlan> {
  const live = new Map<Id, BreakPlan>();
  for (const [key, p] of Object.entries(plans)) {
    const e = own(entries, p.entryId);
    if (!e) return fail(`breakPlans.${key}.entryId`);
    if (p.status !== 'active' || e.archivedAt || e.role) continue;
    const cur = live.get(p.entryId);
    if (!cur || newerPlan(p, cur)) live.set(p.entryId, p);
  }
  const out: Record<Id, BreakPlan> = {};
  for (const [key, p] of Object.entries(plans)) {
    const next: BreakPlan = { ...p, cue: { ...p.cue } };
    if (next.status === 'active' && live.get(p.entryId) !== p) {
      next.status = 'ended';
      next.endedAt = next.updatedAt;
    }
    if (next.status === 'ended') {
      next.endedAt ??= next.updatedAt;
      delete next.reviewOn;
    } else {
      next.reviewOn ??= firstReviewOn(next.startDate);
      delete next.endedAt;
    }
    const cueId = next.cue.precedingEntryId;
    if (cueId !== undefined && !own(entries, cueId)) delete next.cue.precedingEntryId;
    if (next.identityId !== undefined && !own(identities, next.identityId)) delete next.identityId;
    if (next.replacementHabitId !== undefined && !own(habits, next.replacementHabitId)) delete next.replacementHabitId;
    out[key] = next;
  }
  return out;
}

function progress(v: unknown, path: string): Progress {
  const o = obj(v, path);
  return {
    onboardingStep: oneOf(o.onboardingStep, `${path}.onboardingStep`, [
      'welcome',
      'list',
      'identity',
      'rate',
      'summary',
      'done',
    ] as const),
    ...optional<Progress>(o, path, {
      listedAt: isoTime,
      identityAt: isoTime,
      ratedAt: isoTime,
      firstHabitPromptAt: isoTime,
      lastExportAt: isoTime,
      backfillDismissedOn: dateKey,
      awayDeclinedOn: dateKey,
      reminderAskedOn: dateKey,
      backupReminderDismissedOn: dateKey,
      reviewDismissedWeek: dateKey,
    }),
    rhythmAck: absent(o.rhythmAck) ? {} : record(o.rhythmAck, `${path}.rhythmAck`, (x, p) => dateKey(x, p)),
    // Like CheckIn.feelAsked, only a hint: anything but a DateKey is dropped rather than rejected.
    ...(isDateKey(o.feelAskedOn) ? { feelAskedOn: o.feelAskedOn } : {}),
  };
}

// ---------- reflection (SPEC §14.3) ----------

/** Notes are stored as recordWeeklyReview writes them: trimmed, capped, empty ones dropped. */
function weeklyReview(v: unknown, path: string, key: string): WeeklyReview {
  const o = obj(v, path);
  const week = dateKey(o.week, `${path}.week`);
  if (week !== key) fail(`${path}.week`);
  const out: WeeklyReview = { week, at: isoTime(o.at, `${path}.at`) };
  for (const field of ['helped', 'hard', 'next'] as const) {
    if (absent(o[field])) continue;
    const text = reviewNote(str(o[field], `${path}.${field}`));
    if (text !== undefined) out[field] = text;
  }
  return out;
}

function runEntry(v: unknown, path: string): ScorecardRunEntry {
  const o = obj(v, path);
  return {
    id: id(o.id, `${path}.id`),
    label: str(o.label, `${path}.label`),
    rating: o.rating === null ? null : oneOf(o.rating, `${path}.rating`, RATINGS),
    ...optional<ScorecardRunEntry>(o, path, { role: (x, p) => oneOf(x, p, ['wake', 'sleep'] as const) }),
  };
}

/** Shape only. A run is history, so its entries may name ids that no longer exist. */
function scorecardRun(v: unknown, path: string, key: string): ScorecardRun {
  const o = obj(v, path);
  return {
    id: keyedId(o, path, key),
    kind: oneOf(o.kind, `${path}.kind`, ['baseline', 'rerun'] as const),
    on: dateKey(o.on, `${path}.on`),
    at: isoTime(o.at, `${path}.at`),
    entries: list(o.entries, `${path}.entries`, runEntry),
  };
}

/** A review is named by its Monday: one on another day can never be opened, so it is dropped. */
function repairReviews(reviews: Record<DateKey, WeeklyReview>): Record<DateKey, WeeklyReview> {
  return Object.fromEntries(Object.entries(reviews).filter(([, r]) => isMondayKey(r.week)));
}

/** A repeated entry id keeps its first occurrence; a run left with no entries is dropped. */
function repairRuns(runs: Record<Id, ScorecardRun>): Record<Id, ScorecardRun> {
  const out: Record<Id, ScorecardRun> = {};
  for (const [key, run] of Object.entries(runs)) {
    const seen = new Set<Id>();
    const entries = run.entries.filter((e) => {
      if (seen.has(e.id)) return false;
      seen.add(e.id);
      return true;
    });
    if (entries.length > 0) out[key] = { ...run, entries };
  }
  return out;
}

/** At most one active wake and one active sleep bookend: every ordering rule relies on it. */
function checkBookends(entries: Record<string, ScorecardEntry>): void {
  for (const role of ['wake', 'sleep'] as const) {
    const found = Object.values(entries).filter((e) => e.role === role && !e.archivedAt);
    const extra = found[1];
    if (extra) fail(`entries.${extra.id}.role`);
  }
}

/** The highest rev a document keeps as it is. Past 2^53, rev + 1 === rev, and a tab adopts another
 *  tab's save only for a strictly higher rev, so a frozen counter silently ends sync between tabs. A
 *  larger rev (a crafted backup, or one an older build stored from such a file) is not refused: it
 *  restarts at REV_RESTART, from where it counts up exactly and stays under this cap, so the document
 *  heals on its next load and keeps syncing. Pinning it at the cap instead lowered every later save
 *  back to the cap, and no tab adopted another's edit again. A rev at or below the cap is kept as it
 *  is. Nothing the app builds comes near it; a document an older build stored right at the cap can
 *  still cross it while two tabs are open, and then heals when they relaunch. */
export const MAX_REV = 2 ** 52;

/** Where a rev above MAX_REV restarts. Persistence counts a rev from outside the tab (an imported file,
 *  a stored value) for at most this much, so every rev it builds on stays far below MAX_REV. */
export const REV_RESTART = 2 ** 50;

/** Throws DomainError('INVALID_INPUT', detail) on a wrong shape; returns a copy with defaults filled.
 *  Expects schemaVersion === SCHEMA_VERSION (run migrate() first); a newer one throws SCHEMA_NEWER. */
export function validateAppData(raw: unknown): AppData {
  const o = obj(raw, '$');
  if (typeof o.schemaVersion === 'number' && o.schemaVersion > SCHEMA_VERSION) {
    throw new DomainError('SCHEMA_NEWER', o.schemaVersion);
  }
  if (o.schemaVersion !== SCHEMA_VERSION) fail('schemaVersion');
  const entries = record(o.entries, 'entries', entry);
  checkBookends(entries);
  const rev = num(o.rev, 'rev', { int: true, min: 0 });
  // Read in document order, so the first error reported is the first one in the file.
  const head = {
    schemaVersion: SCHEMA_VERSION,
    rev: rev > MAX_REV ? REV_RESTART : rev,
    createdAt: isoTime(o.createdAt, 'createdAt'),
    updatedAt: isoTime(o.updatedAt, 'updatedAt'),
    settings: settings(o.settings, 'settings'),
  } as const;
  const identities = record(o.identities, 'identities', identity);
  const habits = record(o.habits, 'habits', habit);
  const checkIns = record(o.checkIns, 'checkIns', checkIn) as CheckIns;
  const plans = absent(o.breakPlans) ? {} : record(o.breakPlans, 'breakPlans', breakPlan);
  return {
    ...head,
    identities,
    entries,
    habits,
    checkIns,
    breakPlans: repairPlans(entries, plans, habits, identities),
    progress: progress(o.progress, 'progress'),
    weeklyReviews: absent(o.weeklyReviews) ? {} : repairReviews(record(o.weeklyReviews, 'weeklyReviews', weeklyReview)),
    scorecardRuns: absent(o.scorecardRuns) ? {} : repairRuns(record(o.scorecardRuns, 'scorecardRuns', scorecardRun)),
  };
}

export function makeBackup(data: AppData, exportedAt: ISODateTime, appVersion: string): BackupFile {
  return { kind: 'nep-backup', format: 1, appVersion, exportedAt, data };
}

const BACKUP_FORMAT = 1;

/** The largest backup text parseBackup reads, in UTF-16 units: about 100 MB of plain JSON. */
export const MAX_BACKUP_CHARS = 100 * 1024 * 1024;

/** What a backup may bring in. A crafted file can be valid yet hold thousands of habits, or a habit
 *  with a hundred thousand pauses, and every render of Ngày grows with them. The counts sit far above
 *  anything built by hand (selectors assume well under 200 items) and include retired habits and ended
 *  plans. Plan events, check-ins and run entries get no count, because a heavy user legitimately logs
 *  thousands; the file size bounds them. A file over a count is refused; free text over its length is
 *  cut instead, so a user's own backup always restores.
 *  Only parseBackup applies these, never validateAppData: a document already stored always loads. */
export const IMPORT_LIMITS = {
  habits: 1000,
  entries: 2000,
  identities: 500,
  breakPlans: 1000,
  /** Each of one habit's levels, schedules, pauses and tasks. The UI adds one per change the user makes. */
  habitList: 1000,
  /** Those four lists summed over every habit: a thousand habits with full lists would still freeze Ngày. */
  habitListsTotal: 50_000,
  /** Free text (a label, a note, a statement…) longer than this, in code points, is cut to it. */
  textChars: MAX_TEXT,
  /** Any other string, record keys included (an id, a timestamp), in UTF-16 units. No UI makes one
   *  this long, and cutting an id would break what refers to it, so a longer one refuses the file. */
  idChars: MAX_TEXT,
  /** The whole backup text, checked before JSON.parse. */
  backupChars: MAX_BACKUP_CHARS,
} as const;

/** The fields whose string value is text a person typed: every field the validators read with str().
 *  A name some other record uses for a code (a plan review's `cue` and `helped`) changes nothing there,
 *  because validation keeps a code short. A free-text field missing here is refused when over-long,
 *  as every string was before, so forgetting one fails safe. */
const FREE_TEXT_FIELDS: ReadonlySet<string> = new Set([
  'statement',
  'desiredOutcome',
  'label',
  'location',
  'ratingNote',
  'behavior',
  'text',
  'motive',
  'cue',
  'wanted',
  'prep',
  'reward',
  'people',
  'needNote',
  'reframe',
  'pointAndCall',
  'partner',
  'consequence',
  'cueNote',
  'helped',
  'hard',
  'next',
]);

/** `v` with every free-text value cut to IMPORT_LIMITS.textChars code points (clampText). Any other
 *  string over IMPORT_LIMITS.idChars, a record key included, fails. `field` is the key `v` sits under;
 *  an array passes its own to its items. A record keyed by ids holds objects or short codes, so a key
 *  that happens to match a field name changes nothing. `v` is a validated document, so the depth is
 *  that of its shape, and a branch with nothing to cut is returned as it is. */
function cutLongText(v: unknown, field: string): unknown {
  if (typeof v === 'string') {
    if (FREE_TEXT_FIELDS.has(field)) return clampText(v, IMPORT_LIMITS.textChars);
    return v.length > IMPORT_LIMITS.idChars ? fail(field) : v;
  }
  if (Array.isArray(v)) {
    const out = v.map((x) => cutLongText(x, field));
    return out.some((x, i) => x !== v[i]) ? out : v;
  }
  if (!isObj(v)) return v;
  let out: Obj | undefined;
  for (const [k, x] of Object.entries(v)) {
    if (k.length > IMPORT_LIMITS.idChars) fail(field);
    const y = cutLongText(x, k);
    if (y !== x) (out ??= { ...v })[k] = y;
  }
  return out ?? v;
}

const HABIT_LISTS = ['levels', 'schedules', 'pauses', 'tasks'] as const;

/** Refuses a document over an IMPORT_LIMITS count, an over-long id or key, and returns it with its
 *  over-long free text cut. */
function applyImportLimits(d: AppData): AppData {
  for (const key of ['habits', 'entries', 'identities', 'breakPlans'] as const) {
    if (Object.keys(d[key]).length > IMPORT_LIMITS[key]) fail(key);
  }
  let listed = 0;
  for (const [key, h] of Object.entries(d.habits)) {
    for (const list of HABIT_LISTS) {
      if (h[list].length > IMPORT_LIMITS.habitList) fail(`habits.${key}.${list}`);
      listed += h[list].length;
    }
  }
  if (listed > IMPORT_LIMITS.habitListsTotal) fail('habits');
  return cutLongText(d, '$') as AppData;
}

/** JSON.parse -> BackupFile shape -> migrate -> validate -> IMPORT_LIMITS (counts refused, free text
 *  cut) -> the reload check. */
export function parseBackup(
  text: string,
): { ok: true; data: AppData; exportedAt: ISODateTime } | { ok: false; reason: 'invalid' | 'newer' } {
  if (text.length > IMPORT_LIMITS.backupChars) return { ok: false, reason: 'invalid' };
  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch {
    return { ok: false, reason: 'invalid' };
  }
  if (!isObj(parsed) || parsed.kind !== 'nep-backup' || typeof parsed.format !== 'number') {
    return { ok: false, reason: 'invalid' };
  }
  if (parsed.format > BACKUP_FORMAT) return { ok: false, reason: 'newer' };
  if (parsed.format !== BACKUP_FORMAT || typeof parsed.appVersion !== 'string') return { ok: false, reason: 'invalid' };
  if (typeof parsed.exportedAt !== 'string' || Number.isNaN(Date.parse(parsed.exportedAt))) {
    return { ok: false, reason: 'invalid' };
  }
  try {
    const data = applyImportLimits(migrate(parsed.data));
    // The import is stored, and the next launch reads it back through JSON and validateAppData. A
    // document that would not survive that trip is refused now, not found broken at the next launch.
    validateAppData(JSON.parse(JSON.stringify(data)));
    return { ok: true, data, exportedAt: parsed.exportedAt };
  } catch (e) {
    if (e instanceof DomainError && e.code === 'SCHEMA_NEWER') return { ok: false, reason: 'newer' };
    if (e instanceof DomainError) return { ok: false, reason: 'invalid' };
    throw e;
  }
}

/** Counts for the import preview: non-archived entries (bookends included), non-retired habits, done check-ins. */
export function backupSummary(data: AppData): { entries: number; habits: number; done: number } {
  return {
    entries: Object.values(data.entries).filter((e) => !e.archivedAt).length,
    habits: Object.values(data.habits).filter((h) => h.lifecycle !== 'retired').length,
    done: Object.values(data.checkIns).filter((c) => c.status === 'done').length,
  };
}
