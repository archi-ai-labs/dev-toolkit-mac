import type { DateKey, ISODateTime, Minute, Weekday } from './types';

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

/** Monday of the week holding `d` (weeks run T2 … CN, SPEC §14.2): addDays(d, −mondayIndex(weekdayOf(d))). */
export function weekStart(d: DateKey): DateKey {
  return addDays(d, -mondayIndex(weekdayOf(d)));
}

export function minutesOf(d: Date): Minute {
  return d.getHours() * 60 + d.getMinutes();
}

/** The logical day runs from dayStartMin to dayStartMin next day: 00:40 belongs to yesterday. */
export function logicalToday(now: Date, dayStartMin: Minute): DateKey {
  const k = toDateKey(now);
  return minutesOf(now) < dayStartMin ? addDays(k, -1) : k;
}

/** The logical day of a stored instant, for data that has no ctx (the v2 -> v3 baseline run). The only
 *  place that turns an ISO time into a logical day, so the offset is a parameter, never the device's.
 *  local = UTC ms + tzOffsetMin minutes; the date of that local instant, minus one day when its minute
 *  of day < dayStartMin. undefined when Date.parse fails. */
export function logicalDateOf(iso: ISODateTime, tzOffsetMin: number, dayStartMin: Minute): DateKey | undefined {
  const ms = Date.parse(iso);
  if (Number.isNaN(ms)) return undefined;
  // Shifted by the offset, the UTC components of `local` are the wall clock where it was saved.
  const local = ms + tzOffsetMin * 60_000;
  const at = new Date(local);
  const minute = at.getUTCHours() * 60 + at.getUTCMinutes();
  const k = fromUtc(local);
  return minute < dayStartMin ? addDays(k, -1) : k;
}

/** Position of a time inside the logical day, so 23:30 sorts before 00:30. */
export function dayRel(min: Minute, dayStartMin: Minute): number {
  return (((min - dayStartMin) % 1440) + 1440) % 1440;
}

export type DayPart = 'morning' | 'work' | 'evening';
export const DAY_PARTS: readonly DayPart[] = ['morning', 'work', 'evening'];

const MORNING_END: Minute = 11 * 60;
const WORK_END: Minute = 17 * 60;

/** Morning before 11:00, work 11:00 to 17:00, evening after 17:00. Times between midnight and the
 *  logical day start belong to the night before, so they count as evening. */
export function dayPartAt(min: Minute, dayStartMin: Minute): DayPart {
  if (min < dayStartMin) return 'evening';
  if (min < MORNING_END) return 'morning';
  if (min <= WORK_END) return 'work';
  return 'evening';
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
