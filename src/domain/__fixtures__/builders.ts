// Fixed-id builders for domain tests. Not shipped: only *.test.ts files import this.
import {
  SCHEMA_VERSION,
  type AppData,
  type CheckIn,
  type CheckIns,
  type DateKey,
  type Habit,
  type Id,
  type Identity,
  type ScorecardEntry,
  type SkipReason,
} from '../types';
import { defaultProgress, defaultSettings } from '../validation';

export const T0 = '2026-01-01T00:00:00.000Z';

export function entry(id: Id, over: Partial<ScorecardEntry> = {}): ScorecardEntry {
  return {
    id,
    order: 1000,
    label: id,
    kind: 'action',
    schedule: { kind: 'daily' },
    rating: null,
    createdAt: T0,
    updatedAt: T0,
    ...over,
  };
}

export const byId = <T extends { id: Id }>(...list: T[]): Record<Id, T> =>
  Object.fromEntries(list.map((x) => [x.id, x]));

export function identity(id: Id, over: Partial<Identity> = {}): Identity {
  return { id, statement: id, order: 1, createdAt: T0, updatedAt: T0, ...over };
}

export function habit(id: Id, over: Partial<Habit> = {}): Habit {
  const startDate = over.startDate ?? '2026-10-01';
  return {
    id,
    identityId: 'i1',
    behavior: 'Đọc sách 20 phút',
    levels: [{ from: startDate, text: 'Mở sách, đọc 1 trang', reason: 'start' }],
    schedules: [{ from: startDate, value: { kind: 'daily' } }],
    startDate,
    anchor: { type: 'entry', id: 'e1' },
    stackOrder: 1,
    location: 'bàn ăn',
    laws: {},
    tasks: [],
    lifecycle: 'active',
    pauses: [],
    createdAt: T0,
    updatedAt: T0,
    ...over,
  };
}

const base = (habitId: Id, date: DateKey) => ({ habitId, date, loggedAt: `${date}T12:00:00.000Z`, tzOffsetMin: 420 });

export const done = (habitId: Id, date: DateKey, size: 'twoMinute' | 'more' = 'twoMinute'): CheckIn => ({
  ...base(habitId, date),
  status: 'done',
  size,
});
export const skipped = (habitId: Id, date: DateKey, reason: SkipReason = 'other'): CheckIn => ({
  ...base(habitId, date),
  status: 'skipped',
  reason,
});
export const missed = (habitId: Id, date: DateKey): CheckIn => ({ ...base(habitId, date), status: 'missed' });

export const keyed = (...list: CheckIn[]): CheckIns =>
  Object.fromEntries(list.map((c) => [`${c.habitId}|${c.date}`, c])) as CheckIns;

export function appData(over: Partial<AppData> = {}): AppData {
  return {
    schemaVersion: SCHEMA_VERSION,
    rev: 0,
    createdAt: T0,
    updatedAt: T0,
    settings: defaultSettings(),
    identities: {},
    entries: {},
    habits: {},
    checkIns: {},
    breakPlans: {},
    progress: defaultProgress(),
    ...over,
  };
}
