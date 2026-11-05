import { feelSignal, levelAdvice, recentFeels } from './feel';
import { currentLevel, isPaused, isScheduled, scheduleDays } from './schedule';
import { addDays, diffDays, isLoggable, maxDateKey, mondayIndex, weekdayOf } from './time';
import type {
  AppData,
  CalendarCell,
  CheckIn,
  CheckInKey,
  CheckIns,
  DateKey,
  Dated,
  DayStatus,
  Habit,
  HabitStats,
  Id,
  Schedule,
  Settings,
  TodayState,
} from './types';

// Never miss twice, without shaming. SPEC §8.5 (overrides architecture §7.3).
// "Considered days" = days whose dayStatus is done, missed or implicitMiss.

/** Hard cap on any day walk (about ten years), so corrupted dates can never loop for long. */
const MAX_WALK = 3660;

export function checkInKey(habitId: Id, date: DateKey): CheckInKey {
  return `${habitId}|${date}`;
}

export function getCheckIn(checkIns: CheckIns, habitId: Id, date: DateKey): CheckIn | undefined {
  return checkIns[checkInKey(habitId, date)];
}

const isMiss = (s: DayStatus) => s === 'missed' || s === 'implicitMiss';
const isConsidered = (s: DayStatus) => s === 'done' || isMiss(s);

/** notCounted if !isScheduled(h,d) or d >= today; then the check-in status; else unconfirmed
 *  within backfillDays of today, implicitMiss when older. */
export function dayStatus(
  h: Habit,
  checkIns: CheckIns,
  d: DateKey,
  today: DateKey,
  backfillDays: number,
): DayStatus {
  if (d >= today || !isScheduled(h, d)) return 'notCounted';
  const c = getCheckIn(checkIns, h.id, d);
  if (c) return c.status;
  return diffDays(today, d) <= backfillDays ? 'unconfirmed' : 'implicitMiss';
}

/** paused -> 'paused'; today's check-in done/skipped -> that; today < startDate -> 'beforeStart';
 *  !isScheduled -> 'notScheduled'; else 'pending'. (Retired habits are never rendered.)
 *  The check-in comes before the start date so a bonus tap on a before-start habit shows as done and a
 *  re-tap can undo it (SPEC Flow C 3–4). Rhythm numbers ignore that rep: isScheduled is false before
 *  startDate. */
export function todayState(h: Habit, checkIns: CheckIns, today: DateKey): TodayState {
  if (h.lifecycle === 'paused' || isPaused(h, today)) return 'paused';
  const c = getCheckIn(checkIns, h.id, today);
  if (c?.status === 'done' || c?.status === 'skipped') return c.status;
  if (today < h.startDate) return 'beforeStart';
  return isScheduled(h, today) ? 'pending' : 'notScheduled';
}

/** True when `habitId` is the only active habit still pending today, so logging it leaves nothing
 *  waiting (the sound of a closed tally square, SPEC §9 "Sound"). */
export function isLastPending(data: AppData, habitId: Id, today: DateKey): boolean {
  let self = false;
  for (const h of Object.values(data.habits)) {
    if (h.lifecycle !== 'active' || todayState(h, data.checkIns, today) !== 'pending') continue;
    if (h.id !== habitId) return false;
    self = true;
  }
  return self;
}

// ---------- day walks ----------
// The walks run over day numbers against one habit's pauses and schedules read once (HabitDays). They
// report only the days dayStatus counts, newest first, and step over a paused run in one go, so a walk
// costs the days it reports, not the calendar it crosses: a habit paused for years, or holding thousands
// of pauses, walks as fast as a fresh one. Each answer is the one the day-by-day walk over dayStatus
// gives (rhythm.test.ts keeps that walk and compares).

/** Days since 1970-01-01 of the DateKey at `s[at…]`, as diffDays counts them; NaN for anything addDays
 *  never produces (a malformed key, a day past the month's end, a year before 0100). Integer arithmetic
 *  (days_from_civil), so reading every check-in of a large document stays cheap. */
function dayNumber(s: string, at = 0): number {
  if (s.length - at !== 10 || s.charCodeAt(at + 4) !== 45 || s.charCodeAt(at + 7) !== 45) return NaN;
  const y = digits(s, at, at + 4);
  const m = digits(s, at + 5, at + 7);
  const d = digits(s, at + 8, at + 10);
  if (!(y >= 100 && m >= 1 && m <= 12 && d >= 1 && d <= monthDays(y, m))) return NaN;
  const yy = m <= 2 ? y - 1 : y;
  const era = Math.floor(yy / 400);
  const yoe = yy - era * 400;
  const doy = Math.floor((153 * ((m + 9) % 12) + 2) / 5) + d - 1;
  return era * 146_097 + yoe * 365 + Math.floor(yoe / 4) - Math.floor(yoe / 100) + doy - 719_468;
}

function digits(s: string, from: number, to: number): number {
  let n = 0;
  for (let i = from; i < to; i++) {
    const c = s.charCodeAt(i) - 48;
    if (c < 0 || c > 9) return NaN;
    n = n * 10 + c;
  }
  return n;
}

const monthDays = (y: number, m: number) =>
  m === 2 ? (y % 4 === 0 && (y % 100 !== 0 || y % 400 === 0) ? 29 : 28) : m === 4 || m === 6 || m === 9 || m === 11 ? 30 : 31;

/** weekdayOf for a day number: 1970-01-01 was a Thursday. */
const weekdayOfDay = (day: number) => ((day % 7) + 11) % 7;

function maskOf(s: Schedule): number {
  let mask = 0;
  for (const d of scheduleDays(s)) mask |= 1 << d;
  return mask;
}

/** Index of the last of `xs` (ascending) at or before `day`; −1 when none is. */
function lastAtOrBefore(xs: readonly number[], day: number): number {
  let lo = 0;
  let hi = xs.length;
  while (lo < hi) {
    const mid = (lo + hi) >>> 1;
    if ((xs[mid] as number) <= day) lo = mid + 1;
    else hi = mid;
  }
  return lo - 1;
}

/** One habit's calendar on one today, read once for many day lookups. */
interface HabitDays {
  readonly retired: boolean;
  readonly todayKey: DateKey;
  readonly today: number;
  readonly start: number;
  /** The lowest day the rhythm walks visit, max(start, today − MAX_WALK): where the day-by-day walk
   *  stopped, at startDate or after MAX_WALK days. */
  readonly floor: number;
  readonly backfillDays: number;
  readonly checkInOn: (day: number) => CheckIn | undefined;
  /** The pauses that reach into the days any walk visits, merged into disjoint [from, to) runs in
   *  ascending order; `to` is Infinity while a pause is open. */
  readonly pauseFrom: readonly number[];
  readonly pauseTo: readonly number[];
  /** The schedule in force as scheduleOn picks it, as weekday bit masks: segMask[k] from segFrom[k]
   *  (ascending) on, firstMask before segFrom[0]. */
  readonly segFrom: readonly number[];
  readonly segMask: readonly number[];
  readonly firstMask: number;
}

type CheckInsByDay = ReadonlyMap<number, CheckIn>;
const NO_CHECK_INS: CheckInsByDay = new Map();

/** `source` is either the habit's check-ins by day (from indexCheckIns), or the document's check-ins,
 *  looked up by key per visited day: no pass over all of them, for callers that ask about one habit. */
function habitDays(h: Habit, todayKey: DateKey, backfillDays: number, source: CheckIns | CheckInsByDay): HabitDays {
  const today = dayNumber(todayKey);
  const start = dayNumber(h.startDate);
  // pendingConfirmations reaches back backfillDays, which passes MAX_WALK only with a setting no
  // validated document holds.
  const low = Math.max(start, today - (backfillDays > MAX_WALK ? backfillDays : MAX_WALK));

  const runs: { from: number; to: number }[] = [];
  let ordered = true;
  for (const p of h.pauses) {
    const from = dayNumber(p.from);
    const to = p.to === undefined ? Infinity : dayNumber(p.to);
    if (!(from <= today && to > low && to > from)) continue;
    if (runs.length > 0 && from < (runs.at(-1) as { from: number }).from) ordered = false;
    runs.push({ from, to });
  }
  if (!ordered) runs.sort((a, b) => a.from - b.from);
  const pauseFrom: number[] = [];
  const pauseTo: number[] = [];
  for (const { from, to } of runs) {
    const last = pauseTo.length - 1;
    if (last >= 0 && from <= (pauseTo[last] as number)) pauseTo[last] = Math.max(pauseTo[last] as number, to);
    else {
      pauseFrom.push(from);
      pauseTo.push(to);
    }
  }

  // scheduleOn takes the last schedule in list order whose from is <= d. Sorted by (from, list index),
  // that is the largest index among a prefix: validated documents are already in that order.
  const list = h.schedules;
  const order = list.map((s, i) => ({ from: dayNumber(s.from), i }));
  if (order.some((x, k) => k > 0 && x.from < (order[k - 1] as { from: number }).from)) {
    order.sort((a, b) => a.from - b.from || a.i - b.i);
  }
  const masks = new Map<number, number>();
  const maskAt = (i: number) => {
    let m = masks.get(i);
    if (m === undefined) masks.set(i, (m = maskOf((list[i] as Dated<Schedule>).value)));
    return m;
  };
  let latest = -1;
  const segFrom: number[] = [];
  const segMask: number[] = [];
  for (const { from, i } of order) {
    latest = Math.max(latest, i);
    segFrom.push(from);
    segMask.push(maskAt(latest));
  }

  const checkInOn: (day: number) => CheckIn | undefined =
    source instanceof Map
      ? (day) => source.get(day)
      : (day) => getCheckIn(source as CheckIns, h.id, addDays(todayKey, day - today));
  return {
    retired: h.lifecycle === 'retired',
    todayKey,
    today,
    start,
    floor: Math.max(start, today - MAX_WALK),
    backfillDays,
    checkInOn,
    pauseFrom,
    pauseTo,
    segFrom,
    segMask,
    // A habit always has a schedule; none at all schedules no day rather than throwing here.
    firstMask: list.length > 0 ? maskAt(0) : 0,
  };
}

const dayKey = (v: HabitDays, day: number): DateKey => addDays(v.todayKey, day - v.today);

/** isScheduled, for a day in [v.floor, today]. */
function scheduledOn(v: HabitDays, day: number): boolean {
  if (v.retired || day < v.start) return false;
  const p = lastAtOrBefore(v.pauseFrom, day);
  if (p >= 0 && day < (v.pauseTo[p] as number)) return false;
  const k = lastAtOrBefore(v.segFrom, day);
  return ((k >= 0 ? (v.segMask[k] as number) : v.firstMask) & (1 << weekdayOfDay(day))) !== 0;
}

/** dayStatus of a scheduled day before today. */
function statusOn(v: HabitDays, day: number): DayStatus {
  const c = v.checkInOn(day);
  if (c) return c.status;
  return v.today - day <= v.backfillDays ? 'unconfirmed' : 'implicitMiss';
}

/** Calls `visit` with each scheduled day from `from` (before today) down to `lowest` (not before the
 *  start date), newest first, and its dayStatus, until `visit` returns false. Paused runs, and a schedule
 *  naming no weekday, are stepped over whole; any other day off the schedule is at most six days from
 *  the next one on it. */
function walkBack(v: HabitDays, from: number, lowest: number, visit: (day: number, status: DayStatus) => boolean): void {
  if (v.retired) return;
  let p = lastAtOrBefore(v.pauseFrom, from);
  let k = lastAtOrBefore(v.segFrom, from);
  for (let day = from; day >= lowest; ) {
    while (p >= 0 && (v.pauseFrom[p] as number) > day) p--;
    if (p >= 0 && day < (v.pauseTo[p] as number)) {
      day = (v.pauseFrom[p] as number) - 1;
      continue;
    }
    while (k >= 0 && (v.segFrom[k] as number) > day) k--;
    const mask = k >= 0 ? (v.segMask[k] as number) : v.firstMask;
    if (mask === 0) {
      if (k < 0) return;
      day = (v.segFrom[k] as number) - 1;
      continue;
    }
    if (mask & (1 << weekdayOfDay(day)) && !visit(day, statusOn(v, day))) return;
    day--;
  }
}

/** Today joins the considered days only as a scheduled done day: a bonus rep is a vote, not rhythm. */
const todayCountsAsDone = (v: HabitDays) => v.checkInOn(v.today)?.status === 'done' && scheduledOn(v, v.today);

/** How many days the newest-n walk keeps: none for n <= 0, else ⌈n⌉, and every one for NaN. */
const upTo = (n: number) => (n > 0 ? Math.ceil(n) : n <= 0 ? 0 : Infinity);

interface ConsideredDay {
  day: number;
  done: boolean;
}

/** The newest `limit` considered days, newest first: today when it is a scheduled done day and not
 *  before `lowest`, then the past walked back to `lowest`. */
function consideredDays(v: HabitDays, limit: number, lowest: number): ConsideredDay[] {
  const out: ConsideredDay[] = [];
  if (limit <= 0) return out;
  if (v.today >= lowest && todayCountsAsDone(v)) out.push({ day: v.today, done: true });
  if (out.length < limit) {
    walkBack(v, v.today - 1, lowest, (day, s) => {
      if (isConsidered(s)) out.push({ day, done: s === 'done' });
      return out.length < limit;
    });
  }
  return out;
}

const doneOf = (days: readonly ConsideredDay[]) => days.filter((d) => d.done).length;

/** SPEC §8.5 rules 1–5, over at most MAX_WALK days. */
function rhythmOf(v: HabitDays): HabitStats['rhythm'] {
  // Rule 1: showing up today always repairs the rhythm.
  if (v.checkInOn(v.today)?.status === 'done') return { state: 'onTrack', pending: [] };

  // Rule 2: skipped and not-counted days are transparent; stop at the first done or after two others.
  const collected: { date: DateKey; status: DayStatus }[] = [];
  walkBack(v, v.today - 1, v.floor, (day, s) => {
    if (s === 'skipped') return true;
    if (s === 'done') return false;
    collected.push({ date: dayKey(v, day), status: s });
    return collected.length < 2;
  });

  const lastMiss = collected.find((c) => isMiss(c.status))?.date;
  const withMiss = lastMiss === undefined ? {} : { lastMiss };
  // Rule 3.
  if (collected.length === 0) return { state: 'onTrack', pending: [] };
  // Rule 4: never intervene on a day the user has not confirmed.
  const pending = collected.filter((c) => c.status === 'unconfirmed').map((c) => c.date);
  if (pending.length > 0) return { state: 'unconfirmed', pending, ...withMiss };
  // Rule 5.
  return { state: collected.length === 1 ? 'missedOnce' : 'missedTwice', pending: [], ...withMiss };
}

/** Counts each considered done day whose previous considered day, within the walked range, was a miss.
 *  Driven by the habit's done check-ins: each looks back only to the considered day before it, and two
 *  done days never look over the same day, so the cost follows the check-ins, not the habit's age. */
function recoveriesOf(v: HabitDays, byDay: CheckInsByDay): number {
  const afterMiss = (day: number) => {
    let miss = false;
    walkBack(v, day - 1, v.floor, (_, s) => {
      if (!isConsidered(s)) return true;
      miss = isMiss(s);
      return false;
    });
    return miss;
  };
  let count = 0;
  for (const [day, c] of byDay) {
    if (c.status === 'done' && day >= v.floor && day < v.today && scheduledOn(v, day) && afterMiss(day)) count++;
  }
  if (todayCountsAsDone(v) && afterMiss(v.today)) count++;
  return count;
}

function canAnchorOf(h: Habit, days: readonly ConsideredDay[], threshold: Settings['anchorThreshold']): HabitStats['canAnchor'] {
  const kept = days.slice(0, upTo(threshold.window));
  const done = doneOf(kept);
  return {
    ok: done >= threshold.minDone && h.lifecycle === 'active',
    done,
    needed: threshold.minDone,
    window: threshold.window,
    considered: kept.length,
  };
}

/** `days` are the considered days walked back from today to the start date, at least the newest
 *  threshold.window of them. */
function upgradeOf(
  h: Habit,
  today: DateKey,
  days: readonly ConsideredDay[],
  threshold: Settings['upgradeThreshold'],
): HabitStats['upgrade'] {
  const level = currentLevel(h, today);
  const daysOnLevel = diffDays(today, level.from);
  // Only repetitions at the current bar say whether the bar is now too easy. Newest first, so the days
  // on this level are a prefix.
  const from = dayNumber(maxDateKey(h.startDate, level.from));
  const kept = days.filter((d) => d.day >= from).slice(0, upTo(threshold.window));
  const done = doneOf(kept);
  return {
    eligible:
      daysOnLevel >= threshold.minDaysOnLevel &&
      kept.length >= threshold.window &&
      done >= threshold.minDone &&
      h.lifecycle === 'active',
    done,
    window: threshold.window,
    daysOnLevel,
    considered: kept.length,
  };
}

/** SPEC §8.5 rules 1–5. Walks at most MAX_WALK days. */
export function rhythm(h: Habit, checkIns: CheckIns, today: DateKey, backfillDays: number): HabitStats['rhythm'] {
  return rhythmOf(habitDays(h, today, backfillDays, checkIns));
}

const RECENT_DAYS = 30;

/** Last n considered days up to yesterday, plus today if done. */
export function recent(
  h: Habit,
  checkIns: CheckIns,
  today: DateKey,
  backfillDays: number,
  n = RECENT_DAYS,
): { done: number; scheduled: number } {
  const v = habitDays(h, today, backfillDays, checkIns);
  const days = consideredDays(v, upTo(n), v.floor);
  return { done: doneOf(days), scheduled: days.length };
}

/** Chronological walk over considered days; counts each done whose previous considered day was a miss. */
export function recoveries(h: Habit, checkIns: CheckIns, today: DateKey, backfillDays: number): number {
  const byDay = indexCheckIns(checkIns, h.id).byHabit.get(h.id) ?? NO_CHECK_INS;
  return recoveriesOf(habitDays(h, today, backfillDays, byDay), byDay);
}

/** All done check-ins of the habit, any day (bonus days included). */
export function totalReps(habitId: Id, checkIns: CheckIns): number {
  let n = 0;
  for (const c of Object.values(checkIns)) if (c.habitId === habitId && c.status === 'done') n++;
  return n;
}

export function canAnchor(
  h: Habit,
  checkIns: CheckIns,
  today: DateKey,
  threshold: Settings['anchorThreshold'],
  backfillDays: number,
): HabitStats['canAnchor'] {
  const v = habitDays(h, today, backfillDays, checkIns);
  return canAnchorOf(h, consideredDays(v, upTo(threshold.window), v.floor), threshold);
}

export function upgradeEligibility(
  h: Habit,
  checkIns: CheckIns,
  today: DateKey,
  threshold: Settings['upgradeThreshold'],
  backfillDays: number,
): HabitStats['upgrade'] {
  const v = habitDays(h, today, backfillDays, checkIns);
  const from = dayNumber(maxDateKey(h.startDate, currentLevel(h, today).from));
  return upgradeOf(h, today, consideredDays(v, upTo(threshold.window), Math.max(v.floor, from)), threshold);
}

/** A document's check-ins by habit, read in one pass. */
interface CheckInIndex {
  /** Each habit's check-ins by day number, found through the record key the way getCheckIn finds them. */
  readonly byHabit: ReadonlyMap<Id, CheckInsByDay>;
  /** Done check-ins per habit, counted the way totalReps counts them. */
  readonly reps: ReadonlyMap<Id, number>;
}

/** `only` limits the index to one habit, for a caller that asks about that one. */
function indexCheckIns(checkIns: CheckIns, only?: Id): CheckInIndex {
  const byHabit = new Map<Id, Map<number, CheckIn>>();
  const reps = new Map<Id, number>();
  for (const key of Object.keys(checkIns)) {
    const c = checkIns[key as CheckInKey];
    if (!c) continue;
    if (c.status === 'done' && (only === undefined || c.habitId === only)) reps.set(c.habitId, (reps.get(c.habitId) ?? 0) + 1);
    // `${habitId}|${date}`: a date holds no '|', so the habit id is everything before the last one.
    const bar = key.lastIndexOf('|');
    if (bar < 0) continue;
    if (only !== undefined && (bar !== only.length || !key.startsWith(only))) continue;
    const day = dayNumber(key, bar + 1);
    if (Number.isNaN(day)) continue;
    const habitId = only ?? key.slice(0, bar);
    let days = byHabit.get(habitId);
    if (!days) byHabit.set(habitId, (days = new Map()));
    days.set(day, c);
  }
  return { byHabit, reps };
}

/** Monday-first grid of `weeks` rows ending with the week containing today (7 * weeks cells). */
export function calendarCells(
  h: Habit,
  checkIns: CheckIns,
  today: DateKey,
  backfillDays: number,
  weeks = 5,
): CalendarCell[] {
  const thisMonday = addDays(today, -mondayIndex(weekdayOf(today)));
  const first = addDays(thisMonday, -7 * (weeks - 1));
  const cells: CalendarCell[] = [];
  for (let i = 0; i < 7 * weeks; i++) {
    const date = addDays(first, i);
    const isFuture = date > today;
    const c = isFuture ? undefined : getCheckIn(checkIns, h.id, date);
    const cell: CalendarCell = {
      date,
      status: c ? c.status : dayStatus(h, checkIns, date, today, backfillDays),
      isToday: date === today,
      isFuture,
      loggable: isLoggable(date, today, backfillDays),
      paused: isPaused(h, date),
    };
    if (c?.status === 'done') cell.size = c.size;
    if (c?.status === 'skipped') cell.skipReason = c.reason;
    cells.push(cell);
  }
  return cells;
}

/** Habit positions in day order: entries by order, each followed by its stack depth-first by
 *  (stackOrder, createdAt). Mirrors anchors.dayStacks, which rhythm cannot import without a cycle;
 *  used here only to order rows that share a date. */
function dayPositions(data: AppData): Map<Id, number> {
  const children = new Map<string, Habit[]>();
  for (const h of Object.values(data.habits)) {
    if (h.lifecycle === 'retired') continue;
    const key = `${h.anchor.type}:${h.anchor.id}`;
    const kids = children.get(key);
    if (kids) kids.push(h);
    else children.set(key, [h]);
  }
  for (const kids of children.values()) {
    kids.sort(
      (a, b) => a.stackOrder - b.stackOrder || (a.createdAt < b.createdAt ? -1 : a.createdAt > b.createdAt ? 1 : 0),
    );
  }
  const pos = new Map<Id, number>();
  const entries = Object.values(data.entries)
    .filter((e) => !e.archivedAt)
    .sort((a, b) => a.order - b.order);
  for (const e of entries) {
    // Depth-first with an explicit stack, like dayStacks: a chain thousands deep must not overflow.
    const stack: { kids: readonly Habit[]; next: number }[] = [
      { kids: children.get(`entry:${e.id}`) ?? [], next: 0 },
    ];
    for (let top = stack.at(-1); top; top = stack.at(-1)) {
      const h = top.kids[top.next++];
      if (!h) {
        stack.pop();
        continue;
      }
      if (pos.has(h.id)) continue;
      pos.set(h.id, pos.size);
      stack.push({ kids: children.get(`habit:${h.id}`) ?? [], next: 0 });
    }
  }
  return pos;
}

/** Every active, non-paused habit; dates in [today − backfillDays, yesterday] with status
 *  'unconfirmed'; newest first, then habit timeline order. */
export function pendingConfirmations(data: AppData, today: DateKey): { habitId: Id; date: DateKey }[] {
  const { backfillDays } = data.settings;
  const out: { habitId: Id; date: DateKey; pos: number }[] = [];
  const positions = dayPositions(data);
  let index: CheckInIndex | undefined;
  for (const h of Object.values(data.habits)) {
    if (h.lifecycle !== 'active' || isPaused(h, today)) continue;
    index ??= indexCheckIns(data.checkIns);
    const v = habitDays(h, today, backfillDays, index.byHabit.get(h.id) ?? NO_CHECK_INS);
    const pos = positions.get(h.id) ?? Number.MAX_SAFE_INTEGER;
    walkBack(v, v.today - 1, Math.max(v.start, v.today - backfillDays), (day, s) => {
      if (s === 'unconfirmed') out.push({ habitId: h.id, date: dayKey(v, day), pos });
      return true;
    });
  }
  out.sort((a, b) => (a.date === b.date ? a.pos - b.pos : a.date < b.date ? 1 : -1));
  return out.map(({ habitId, date }) => ({ habitId, date }));
}

/** Every number habitStats gives, from one HabitDays: the considered days are walked once for recent,
 *  canAnchor and upgrade together. */
function statsOf(data: AppData, h: Habit, today: DateKey, byDay: CheckInsByDay, reps: number): HabitStats {
  const { backfillDays, anchorThreshold, upgradeThreshold } = data.settings;
  const { checkIns } = data;
  const v = habitDays(h, today, backfillDays, byDay);
  const state = rhythmOf(v);
  const days = consideredDays(
    v,
    Math.max(upTo(RECENT_DAYS), upTo(anchorThreshold.window), upTo(upgradeThreshold.window)),
    v.floor,
  );
  const latest = days.slice(0, upTo(RECENT_DAYS));
  const upgrade = upgradeOf(h, today, days, upgradeThreshold);
  const recentFeel = recentFeels(h, checkIns, today);
  const signal = feelSignal(recentFeel);
  const feel: HabitStats['feel'] = signal === undefined ? { recent: recentFeel } : { recent: recentFeel, signal };
  return {
    today: todayState(h, checkIns, today),
    rhythm: state,
    totalReps: reps,
    recent: { done: doneOf(latest), scheduled: latest.length },
    recoveries: recoveriesOf(v, byDay),
    canAnchor: canAnchorOf(h, days, anchorThreshold),
    upgrade,
    feel,
    advice: levelAdvice(h, { rhythm: state, upgrade, feel }, upgradeThreshold),
  };
}

/** One habit's stats. Reads the document's check-ins once, as totalReps always did; for many habits of
 *  one document, habitStatsFor reads them once for all. */
export function habitStats(data: AppData, h: Habit, today: DateKey): HabitStats {
  const index = indexCheckIns(data.checkIns, h.id);
  return statsOf(data, h, today, index.byHabit.get(h.id) ?? NO_CHECK_INS, index.reps.get(h.id) ?? 0);
}

/** habitStats for any habit of one document on one day. The check-ins are grouped by habit on the first
 *  ask, and each habit's stats are kept once worked out, so a whole day costs about the size of the
 *  document. Build one per (document, today): what it keeps goes stale once either changes. */
export function habitStatsFor(data: AppData, today: DateKey): (h: Habit) => HabitStats {
  let index: CheckInIndex | undefined;
  const kept = new Map<Habit, HabitStats>();
  return (h) => {
    let stats = kept.get(h);
    if (!stats) {
      index ??= indexCheckIns(data.checkIns);
      stats = statsOf(data, h, today, index.byHabit.get(h.id) ?? NO_CHECK_INS, index.reps.get(h.id) ?? 0);
      kept.set(h, stats);
    }
    return stats;
  };
}
