import { LANG } from './lang';
import type { DateKey, Minute, Schedule, Weekday } from '../domain/types';
import { common } from './vi/common';

// Display formatting. Strings exist only at the UI edge; domain works in Minute/DateKey.
// copy/ imports only types from domain (architecture §2), so date keys are parsed locally.

// People often type the whole sentence; the prefix is already on screen.
const STATEMENT_PREFIX = new RegExp(`^${common.identityPrefix}\\s+`, 'iu');
/** An identity statement without the "Tôi là người" the user may have typed. */
export const cleanStatement = (raw: string): string => raw.normalize('NFC').trim().replace(STATEMENT_PREFIX, '').trim();

const pad2 = (n: number) => String(n).padStart(2, '0');

/** Civil parts of a 'YYYY-MM-DD' key; the weekday is computed in UTC, so no DST shift applies. */
function civil(k: DateKey): { y: number; m: number; d: number; weekday: Weekday } {
  const [y = NaN, m = NaN, d = NaN] = k.split('-').map(Number);
  return { y, m, d, weekday: new Date(Date.UTC(y, m - 1, d)).getUTCDay() as Weekday };
}

/** Monday-first order used by every weekday list in the UI (T2 … CN). */
export const MONDAY_FIRST: readonly Weekday[] = [1, 2, 3, 4, 5, 6, 0];

const WEEKDAY_EN: Record<Weekday, string> = { 0: 'Sun', 1: 'Mon', 2: 'Tue', 3: 'Wed', 4: 'Thu', 5: 'Fri', 6: 'Sat' };

const WEEKDAY_SHORT: Record<Weekday, string> = { 0: 'CN', 1: 'T2', 2: 'T3', 3: 'T4', 4: 'T5', 5: 'T6', 6: 'T7' };

const WEEKDAY_NAME: Record<Weekday, string> = {
  0: 'Chủ nhật',
  1: 'thứ Hai',
  2: 'thứ Ba',
  3: 'thứ Tư',
  4: 'thứ Năm',
  5: 'thứ Sáu',
  6: 'thứ Bảy',
};

/** Sentence-start form: "Thứ Hai", "Chủ nhật". */
const weekdayTitle = (w: Weekday): string => {
  const name = WEEKDAY_NAME[w];
  return name.charAt(0).toUpperCase() + name.slice(1);
};

/** 405 -> '06:45'. Values outside one day wrap (1450 -> '00:10'). */
export function formatMin(min: Minute): string {
  const m = ((Math.round(min) % 1440) + 1440) % 1440;
  return `${pad2(Math.floor(m / 60))}:${pad2(m % 60)}`;
}

/** '06:45' | '6:45' -> 405; anything else -> undefined. */
export function parseHHmm(s: string): Minute | undefined {
  const match = /^(\d{1,2}):(\d{2})$/.exec(s.trim());
  if (!match) return undefined;
  const h = Number(match[1]);
  const m = Number(match[2]);
  if (h > 23 || m > 59) return undefined;
  return h * 60 + m;
}

/** '2026-10-22' -> 'Thứ Năm, 22 tháng 10'. */
export function formatDateLong(k: DateKey): string {
  const { m, d, weekday } = civil(k);
  return `${weekdayTitle(weekday)}, ${d} tháng ${m}`;
}

/** '2026-10-21' -> 'Thứ Tư 21/10'. */
export function formatDateShort(k: DateKey): string {
  const { m, d, weekday } = civil(k);
  const day = LANG === 'en' ? WEEKDAY_EN[weekday] : weekdayTitle(weekday);
  return `${day} ${pad2(d)}/${pad2(m)}`;
}

/** '2026-10-12' -> '12/10': the week bounds on R1 and Bản thân (SPEC §14.7). */
export function formatDayMonth(k: DateKey): string {
  const { m, d } = civil(k);
  return `${pad2(d)}/${pad2(m)}`;
}

/** '2026-10-21' -> '21/10/2026'. */
export function formatDateNumeric(k: DateKey): string {
  const { y, m, d } = civil(k);
  return `${pad2(d)}/${pad2(m)}/${String(y).padStart(4, '0')}`;
}

/** 1 -> 'T2' … 6 -> 'T7', 0 -> 'CN'. */
export function weekdayShort(w: Weekday): string {
  return WEEKDAY_SHORT[w];
}

/** 1 -> 'thứ Hai' … 6 -> 'thứ Bảy', 0 -> 'Chủ nhật'. */
export function weekdayName(w: Weekday): string {
  return WEEKDAY_NAME[w];
}

export const mondayFirst = (days: readonly Weekday[]): Weekday[] => {
  const set = new Set(days);
  return MONDAY_FIRST.filter((d) => set.has(d));
};

/** [6, 0] -> 'thứ Bảy và Chủ nhật'; [1, 3, 5] -> 'thứ Hai, thứ Tư và thứ Sáu'. Monday-first order. */
export function weekdayList(days: readonly Weekday[]): string {
  const names = mondayFirst(days).map(weekdayName);
  if (names.length <= 1) return names.join('');
  return `${names.slice(0, -1).join(', ')} và ${names.slice(-1).join('')}`;
}

/** 'Hằng ngày' | 'Ngày làm việc' | 'Cuối tuần' | 'T2, T4, T6'. */
export function scheduleLabel(s: Schedule): string {
  switch (s.kind) {
    case 'daily':
      return common.schedule.daily;
    case 'weekdays':
      return common.schedule.weekdays;
    case 'weekends':
      return common.schedule.weekends;
    case 'custom':
      return mondayFirst(s.days).map(weekdayShort).join(', ');
  }
}

/** Whole and half hours, rounded to the nearest half hour: 150 -> { hours: 2, half: true }. */
function halfHours(min: number): { hours: number; half: boolean } {
  const halves = Math.round(min / 30);
  return { hours: Math.floor(halves / 2), half: halves % 2 === 1 };
}

/** "2 tiếng rưỡi" style: a length of time is always in "tiếng", never "giờ", which reads as a clock time.
 *  Durations under an hour stay in minutes. */
function spokenDuration(min: number): string {
  if (min < 60) return `${Math.max(0, Math.round(min))} phút`;
  const { hours, half } = halfHours(min);
  return half ? `${hours} tiếng rưỡi` : `${hours} tiếng`;
}

/** Compressed-gap label: 300 -> '5 tiếng', 150 -> '2 tiếng rưỡi', 45 -> '45 phút'. */
export function formatGap(min: number): string {
  return spokenDuration(min);
}

/** Sleep band: 420 -> 'khoảng 7 tiếng', 450 -> 'khoảng 7 tiếng rưỡi'. In "tiếng", like the gaps:
 *  "7 giờ rưỡi" reads as the time 07:30 (2026-10-24). */
export function formatSleep(min: number): string {
  return `khoảng ${spokenDuration(min)}`;
}

/** One decimal when x >= 1, two otherwise, Vietnamese decimal comma: 37.78 -> '37,8', 0.0255 -> '0,03'. */
export function formatCompound(x: number): string {
  return x.toFixed(x >= 1 ? 1 : 2).replace('.', ',');
}

/** 0 -> 'hôm nay', 1 -> 'hôm qua', n -> '{n} ngày trước'. */
export function relativeDays(n: number): string {
  if (LANG === 'en') return n <= 0 ? 'today' : n === 1 ? 'yesterday' : `${n} days ago`;
  if (n <= 0) return 'hôm nay';
  if (n === 1) return 'hôm qua';
  return `${n} ngày trước`;
}
