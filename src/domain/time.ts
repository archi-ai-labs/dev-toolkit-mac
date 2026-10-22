import type { DateKey, Minute, Weekday } from './types';

// Civil-date helpers. Date keys are calendar dates, so all arithmetic goes
// through Date.UTC: no DST, no 86_400_000-ms assumptions on local instants.
// Only toDateKey/minutesOf/logicalToday read local components of a passed-in Date.

const DAY_MS = 86_400_000;
const pad = (n: number, width = 2) => String(n).padStart(width, '0');

/** A real calendar date: Date.UTC rolls '2026-02-30' over to March, so the key must round-trip. */
export const isDateKey = (s: unknown): s is DateKey =>
  typeof s === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(s) && fromUtc(utcOf(s)) === s;

/** Local calendar date of `d`. Never toISOString().slice(0, 10): that is UTC. */
export function toDateKey(d: Date): DateKey {
  return `${pad(d.getFullYear(), 4)}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
}

export function parseDateKey(k: DateKey): { y: number; m: number; d: number } {
  const [y = NaN, m = NaN, d = NaN] = k.split('-').map(Number);
  return { y, m, d };
}

function utcOf(k: DateKey): number {
  const { y, m, d } = parseDateKey(k);
  return Date.UTC(y, m - 1, d);
}

function fromUtc(ms: number): DateKey {
  const dt = new Date(ms);
  return `${pad(dt.getUTCFullYear(), 4)}-${pad(dt.getUTCMonth() + 1)}-${pad(dt.getUTCDate())}`;
}

export function addDays(k: DateKey, n: number): DateKey {
  return fromUtc(utcOf(k) + n * DAY_MS);
}

/** a − b in whole days. diffDays(today, yesterday) === 1. */
export function diffDays(a: DateKey, b: DateKey): number {
  return Math.round((utcOf(a) - utcOf(b)) / DAY_MS);
}

export function weekdayOf(k: DateKey): Weekday {
  return new Date(utcOf(k)).getUTCDay() as Weekday;
}

/** Monday-first index: T2 = 0 … CN = 6. */
export const mondayIndex = (w: Weekday): number => (w + 6) % 7;

export function minutesOf(d: Date): Minute {
  return d.getHours() * 60 + d.getMinutes();
}

/** The logical day runs from dayStartMin to dayStartMin next day: 00:40 belongs to yesterday. */
export function logicalToday(now: Date, dayStartMin: Minute): DateKey {
  const k = toDateKey(now);
  return minutesOf(now) < dayStartMin ? addDays(k, -1) : k;
}

/** Position of a time inside the logical day, so 23:30 sorts before 00:30. */
export function dayRel(min: Minute, dayStartMin: Minute): number {
  return (((min - dayStartMin) % 1440) + 1440) % 1440;
}

export function isLoggable(date: DateKey, today: DateKey, backfillDays: number): boolean {
  const d = diffDays(today, date);
  return d >= 0 && d <= backfillDays;
}

/** A habit whose cue already passed today starts tomorrow. Unknown time -> today. */
export function startDateFor(
  anchorEndMin: Minute | undefined,
  nowMin: Minute,
  today: DateKey,
  dayStartMin: Minute,
): DateKey {
  if (anchorEndMin === undefined) return today;
  return dayRel(anchorEndMin % 1440, dayStartMin) > dayRel(nowMin, dayStartMin) ? today : addDays(today, 1);
}

export const minDateKey = (a: DateKey, b: DateKey): DateKey => (a <= b ? a : b);
export const maxDateKey = (a: DateKey, b: DateKey): DateKey => (a >= b ? a : b);
