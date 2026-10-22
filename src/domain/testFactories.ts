// Fixed-id builders for domain tests. Imported only by *.test.ts files.
import { emptyData } from './empty';
import { checkInKey } from './rhythm';
import { addDays } from './time';
import type {
  AnchorRef,
  AppData,
  BreakDraft,
  BreakPlan,
  CheckIn,
  Ctx,
  DateKey,
  DoneSize,
  Habit,
  HabitDraft,
  Id,
  Identity,
  Minute,
  PlanEvent,
  Schedule,
  ScorecardEntry,
  Settings,
  SkipReason,
} from './types';

/** Thứ Năm, 22 tháng 10 2026. */
export const TODAY: DateKey = '2026-10-22';
export const NOW_ISO = '2026-10-22T03:00:00.000Z';

export const back = (n: number, from: DateKey = TODAY): DateKey => addDays(from, -n);
export const hm = (h: number, m = 0): Minute => h * 60 + m;
export const entryRef = (id: Id): AnchorRef => ({ type: 'entry', id });
export const habitRef = (id: Id): AnchorRef => ({ type: 'habit', id });

/** Deterministic ids: id-1, id-2, … */
export function idGen(prefix = 'id'): () => Id {
  let n = 0;
  return () => `${prefix}-${++n}`;
}

export function makeCtx(over: Partial<Ctx> = {}): Ctx {
  return { now: NOW_ISO, today: TODAY, nowMin: hm(10), tzOffsetMin: 420, newId: idGen(), ...over };
}

export function makeEntry(over: Partial<ScorecardEntry> & { id: Id }): ScorecardEntry {
  return {
    order: 2000,
    label: over.id,
    kind: 'action',
    schedule: { kind: 'daily' },
    rating: null,
    createdAt: NOW_ISO,
    updatedAt: NOW_ISO,
    ...over,
  };
}

export const wake = (over: Partial<ScorecardEntry> = {}) =>
  makeEntry({ id: 'wake', role: 'wake', label: 'Thức dậy', order: 1000, timeMin: hm(6, 30), ...over });
export const sleep = (over: Partial<ScorecardEntry> = {}) =>
  makeEntry({ id: 'sleep', role: 'sleep', label: 'Đi ngủ', order: 1_000_000, timeMin: hm(23), ...over });

export function makeIdentity(over: Partial<Identity> & { id: Id }): Identity {
  return { statement: 'đọc sách', order: 1, createdAt: NOW_ISO, updatedAt: NOW_ISO, ...over };
}

export interface HabitInit extends Partial<Habit> {
  id: Id;
  /** Shorthand for schedules: [{ from: startDate, value: schedule }]. */
  schedule?: Schedule;
  /** Shorthand for levels: [{ from: startDate, text: twoMinute, reason: 'start' }]. */
  twoMinute?: string;
}

export function makeHabit(init: HabitInit): Habit {
  const { schedule, twoMinute, ...over } = init;
  const startDate = over.startDate ?? back(60);
  return {
    identityId: 'ident',
    behavior: 'Đọc sách 20 phút',
    levels: [{ from: startDate, text: twoMinute ?? `${over.id} 2 phút`, reason: 'start' }],
    schedules: [{ from: startDate, value: schedule ?? { kind: 'daily' } }],
    startDate,
    anchor: entryRef('e1'),
    stackOrder: 1,
    location: 'bàn ăn',
    laws: {},
    tasks: [],
    lifecycle: 'active',
    pauses: [],
    createdAt: NOW_ISO,
    updatedAt: NOW_ISO,
    ...over,
  };
}

export function checkIn(habitId: Id, date: DateKey, status: 'done', size?: DoneSize): CheckIn;
export function checkIn(habitId: Id, date: DateKey, status: 'skipped', reason?: SkipReason): CheckIn;
export function checkIn(habitId: Id, date: DateKey, status: 'missed'): CheckIn;
export function checkIn(habitId: Id, date: DateKey, status: CheckIn['status'], extra?: string): CheckIn {
  const base = { habitId, date, loggedAt: `${date}T01:00:00.000Z`, tzOffsetMin: 420 };
  if (status === 'done') return { ...base, status, size: (extra as DoneSize | undefined) ?? 'twoMinute' };
  if (status === 'skipped') return { ...base, status, reason: (extra as SkipReason | undefined) ?? 'other' };
  return { ...base, status };
}

/** Done check-ins for every day in [from, to] (inclusive), except the listed dates. */
export function doneRange(habitId: Id, from: DateKey, to: DateKey, except: DateKey[] = []): CheckIn[] {
  const out: CheckIn[] = [];
  for (let d = from; d <= to; d = addDays(d, 1)) if (!except.includes(d)) out.push(checkIn(habitId, d, 'done'));
  return out;
}

/** A break plan on `entryId` (default 'minus') started a week ago, with one pending 'hide' task.
 *  Active by default (reviewOn = startDate + 7); `status: 'ended'` gives endedAt and no reviewOn. */
export function makePlan(over: Partial<BreakPlan> & { id: Id }): BreakPlan {
  const startDate = over.startDate ?? back(7);
  const status = over.status ?? 'active';
  return {
    entryId: 'minus',
    cue: { feelings: [] },
    invisible: [{ id: `${over.id}-t1`, text: 'Chuyển cục sạc ra khỏi phòng ngủ', createdAt: NOW_ISO }],
    difficult: [],
    events: [],
    reviews: [],
    startDate,
    status,
    ...(status === 'active' ? { reviewOn: addDays(startDate, 7) } : { endedAt: NOW_ISO }),
    createdAt: NOW_ISO,
    updatedAt: NOW_ISO,
    ...over,
  };
}

/** An avoided event on `date`; `i` (0–59) keeps several on one day apart, in that order. */
export const avoidedEvent = (date: DateKey, i = 0): PlanEvent => ({
  date,
  at: `${date}T02:${String(i).padStart(2, '0')}:00.000Z`,
  type: 'avoided',
});

export const slipEvent = (date: DateKey, cueNote?: string): PlanEvent => ({
  date,
  at: `${date}T03:00:00.000Z`,
  type: 'slip',
  ...(cueNote === undefined ? {} : { cueNote }),
});

/** A plan-wizard draft for entry 'minus' with one hide task. */
export function makeBreakDraft(over: Partial<BreakDraft> = {}): BreakDraft {
  return {
    entryId: 'minus',
    feelings: [],
    hide: ['Chuyển cục sạc ra khỏi phòng ngủ'],
    block: [],
    statementKind: 'iAmNot',
    startedAt: NOW_ISO,
    ...over,
  };
}

export interface DataInit {
  entries?: ScorecardEntry[];
  habits?: Habit[];
  identities?: Identity[];
  checkIns?: CheckIn[];
  plans?: BreakPlan[];
  settings?: Partial<Settings>;
}

/** A document with the given records. Default: bookends, one entry e1 (07:00 Pha cà phê) and one identity. */
export function makeData(init: DataInit = {}): AppData {
  const base = emptyData(NOW_ISO);
  const entries = init.entries ?? [
    wake(),
    makeEntry({ id: 'e1', label: 'Pha cà phê', order: 2000, timeMin: hm(7), location: 'bàn ăn' }),
    sleep(),
  ];
  const identities = init.identities ?? [makeIdentity({ id: 'ident' })];
  return {
    ...base,
    settings: { ...base.settings, ...init.settings },
    entries: Object.fromEntries(entries.map((e) => [e.id, e])),
    identities: Object.fromEntries(identities.map((i) => [i.id, i])),
    habits: Object.fromEntries((init.habits ?? []).map((h) => [h.id, h])),
    checkIns: Object.fromEntries((init.checkIns ?? []).map((c) => [checkInKey(c.habitId, c.date), c])),
    breakPlans: Object.fromEntries((init.plans ?? []).map((p) => [p.id, p])),
  };
}

/** The plan with that id; fails the test when it is missing. */
export function planIn(data: AppData, id: Id): BreakPlan {
  const p = data.breakPlans[id];
  if (!p) throw new Error(`no plan ${id}`);
  return p;
}

/** The habit with that id; fails the test when it is missing. */
export function habitIn(data: AppData, id: Id): Habit {
  const h = data.habits[id];
  if (!h) throw new Error(`no habit ${id}`);
  return h;
}

/** The entry with that id; fails the test when it is missing. */
export function entryIn(data: AppData, id: Id): ScorecardEntry {
  const e = data.entries[id];
  if (!e) throw new Error(`no entry ${id}`);
  return e;
}

export function makeDraft(over: Partial<HabitDraft> = {}): HabitDraft {
  return { mode: 'create', laws: {}, dismissed: [], startedAt: NOW_ISO, ...over };
}

/** A complete create-mode draft anchored to e1. */
export function completeDraft(over: Partial<HabitDraft> = {}): HabitDraft {
  return makeDraft({
    anchor: entryRef('e1'),
    identity: { existingId: 'ident' },
    behavior: 'Đọc sách 20 phút',
    schedule: { kind: 'daily' },
    twoMinute: 'Mở sách, đọc 1 trang',
    location: 'bàn ăn',
    ...over,
  });
}
