import { weekdayOf } from './time';
import type { DateKey, Habit, HabitLevel, Schedule, ScorecardEntry, Weekday } from './types';

const ALL: readonly Weekday[] = [0, 1, 2, 3, 4, 5, 6];
const WEEKDAYS: readonly Weekday[] = [1, 2, 3, 4, 5];
const WEEKENDS: readonly Weekday[] = [0, 6];

export const DAILY: Schedule = { kind: 'daily' };

export function scheduleDays(s: Schedule): ReadonlySet<Weekday> {
  switch (s.kind) {
    case 'daily':
      return new Set(ALL);
    case 'weekdays':
      return new Set(WEEKDAYS);
    case 'weekends':
      return new Set(WEEKENDS);
    case 'custom':
      return new Set(s.days);
  }
}

const sameDays = (a: readonly Weekday[], b: readonly Weekday[]) =>
  a.length === b.length && a.every((d, i) => d === b[i]);

/** Canonical form: all 7 -> daily; T2–T6 -> weekdays; T7+CN -> weekends; else custom. Empty -> null. */
export function normalizeSchedule(days: Iterable<Weekday>): Schedule | null {
  const sorted = [...new Set(days)].sort((a, b) => a - b);
  if (sorted.length === 0) return null;
  if (sorted.length === 7) return { kind: 'daily' };
  if (sameDays(sorted, WEEKDAYS)) return { kind: 'weekdays' };
  if (sameDays(sorted, WEEKENDS)) return { kind: 'weekends' };
  return { kind: 'custom', days: sorted };
}

export function sameSchedule(a: Schedule, b: Schedule): boolean {
  const da = [...scheduleDays(a)].sort();
  const db = [...scheduleDays(b)].sort();
  return sameDays(da, db);
}

/** gap = habit days the anchor does not cover, ascending. */
export function covers(anchor: Schedule, habit: Schedule): { ok: boolean; gap: Weekday[] } {
  const a = scheduleDays(anchor);
  const gap = [...scheduleDays(habit)].filter((d) => !a.has(d)).sort((x, y) => x - y);
  return { ok: gap.length === 0, gap };
}

/** Days in both, normalised. null when they share no day. */
export function intersectSchedules(a: Schedule, b: Schedule): Schedule | null {
  const db = scheduleDays(b);
  return normalizeSchedule([...scheduleDays(a)].filter((d) => db.has(d)));
}

/** Effective-dated lookup: the last entry with from <= d; before the first, the first. */
function lastFrom<T extends { from: DateKey }>(list: readonly T[], d: DateKey): T {
  let found = list[0] as T;
  for (const item of list) if (item.from <= d) found = item;
  return found;
}

export function scheduleOn(h: Habit, d: DateKey): Schedule {
  return lastFrom(h.schedules, d).value;
}

export function currentLevel(h: Habit, d: DateKey): HabitLevel {
  return lastFrom(h.levels, d);
}

export function isPaused(h: Habit, d: DateKey): boolean {
  return h.pauses.some((p) => p.from <= d && (p.to === undefined || d < p.to));
}

export function isScheduled(h: Habit, d: DateKey): boolean {
  return (
    d >= h.startDate &&
    h.lifecycle !== 'retired' &&
    !isPaused(h, d) &&
    scheduleDays(scheduleOn(h, d)).has(weekdayOf(d))
  );
}

export function entryScheduledOn(e: ScorecardEntry, d: DateKey): boolean {
  return scheduleDays(e.schedule).has(weekdayOf(d));
}
