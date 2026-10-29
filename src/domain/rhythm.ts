import { feelSignal, levelAdvice, recentFeels } from './feel';
import { currentLevel, isPaused, isScheduled } from './schedule';
import { addDays, diffDays, isLoggable, maxDateKey, mondayIndex, weekdayOf } from './time';
import type {
  AppData,
  CalendarCell,
  CheckIn,
  CheckInKey,
  CheckIns,
  DateKey,
  DayStatus,
  Habit,
  HabitStats,
  Id,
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

/** Yesterday, the day before, … down to `floor` (inclusive), at most MAX_WALK days. */
function* daysBackFrom(today: DateKey, floor: DateKey): Generator<DateKey> {
  let d = addDays(today, -1);
  for (let i = 0; i < MAX_WALK && d >= floor; i++, d = addDays(d, -1)) yield d;
}

/** Today joins the considered days only as a scheduled done day: a bonus rep is a vote, not rhythm. */
function todayCountsAsDone(h: Habit, checkIns: CheckIns, today: DateKey): boolean {
  return getCheckIn(checkIns, h.id, today)?.status === 'done' && isScheduled(h, today);
}

/** The newest `n` considered days, newest first: today when it is a scheduled done day, then the past
 *  walked back to `floor`. */
function lastConsidered(
  h: Habit,
  checkIns: CheckIns,
  today: DateKey,
  backfillDays: number,
  n: number,
  floor: DateKey = h.startDate,
): { date: DateKey; done: boolean }[] {
  const out: { date: DateKey; done: boolean }[] = [];
  if (n <= 0) return out;
  if (today >= floor && todayCountsAsDone(h, checkIns, today)) out.push({ date: today, done: true });
  for (const d of daysBackFrom(today, floor)) {
    if (out.length >= n) break;
    const s = dayStatus(h, checkIns, d, today, backfillDays);
    if (isConsidered(s)) out.push({ date: d, done: s === 'done' });
  }
  return out;
}

/** SPEC §8.5 rules 1–5. Hard cap 3660 iterations. */
export function rhythm(h: Habit, checkIns: CheckIns, today: DateKey, backfillDays: number): HabitStats['rhythm'] {
  // Rule 1: showing up today always repairs the rhythm.
  if (getCheckIn(checkIns, h.id, today)?.status === 'done') return { state: 'onTrack', pending: [] };

  // Rule 2: skipped and not-counted days are transparent; stop at the first done or after two others.
  const collected: { date: DateKey; status: DayStatus }[] = [];
  for (const d of daysBackFrom(today, h.startDate)) {
    const s = dayStatus(h, checkIns, d, today, backfillDays);
    if (s === 'notCounted' || s === 'skipped') continue;
    if (s === 'done') break;
    collected.push({ date: d, status: s });
    if (collected.length === 2) break;
  }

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

/** Last n considered days up to yesterday, plus today if done. */
export function recent(
  h: Habit,
  checkIns: CheckIns,
  today: DateKey,
  backfillDays: number,
  n = 30,
): { done: number; scheduled: number } {
  const days = lastConsidered(h, checkIns, today, backfillDays, n);
  return { done: days.filter((d) => d.done).length, scheduled: days.length };
}

/** Chronological walk over considered days; counts each done whose previous considered day was a miss. */
export function recoveries(h: Habit, checkIns: CheckIns, today: DateKey, backfillDays: number): number {
  const statuses: DayStatus[] = [];
  for (const d of daysBackFrom(today, h.startDate)) statuses.push(dayStatus(h, checkIns, d, today, backfillDays));
  statuses.reverse();
  if (todayCountsAsDone(h, checkIns, today)) statuses.push('done');

  let count = 0;
  let prev: DayStatus | undefined;
  for (const s of statuses) {
    if (!isConsidered(s)) continue;
    if (s === 'done' && prev !== undefined && isMiss(prev)) count++;
    prev = s;
  }
  return count;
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
  const days = lastConsidered(h, checkIns, today, backfillDays, threshold.window);
  const done = days.filter((d) => d.done).length;
  return {
    ok: done >= threshold.minDone && h.lifecycle === 'active',
    done,
    needed: threshold.minDone,
    window: threshold.window,
    considered: days.length,
  };
}

export function upgradeEligibility(
  h: Habit,
  checkIns: CheckIns,
  today: DateKey,
  threshold: Settings['upgradeThreshold'],
  backfillDays: number,
): HabitStats['upgrade'] {
  const level = currentLevel(h, today);
  const daysOnLevel = diffDays(today, level.from);
  // Only repetitions at the current bar say whether the bar is now too easy.
  const days = lastConsidered(h, checkIns, today, backfillDays, threshold.window, maxDateKey(h.startDate, level.from));
  const done = days.filter((d) => d.done).length;
  return {
    eligible:
      daysOnLevel >= threshold.minDaysOnLevel &&
      days.length >= threshold.window &&
      done >= threshold.minDone &&
      h.lifecycle === 'active',
    done,
    window: threshold.window,
    daysOnLevel,
    considered: days.length,
  };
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
  for (const h of Object.values(data.habits)) {
    if (h.lifecycle !== 'active' || isPaused(h, today)) continue;
    for (let back = 1; back <= backfillDays; back++) {
      const date = addDays(today, -back);
      if (dayStatus(h, data.checkIns, date, today, backfillDays) === 'unconfirmed') {
        out.push({ habitId: h.id, date, pos: positions.get(h.id) ?? Number.MAX_SAFE_INTEGER });
      }
    }
  }
  out.sort((a, b) => (a.date === b.date ? a.pos - b.pos : a.date < b.date ? 1 : -1));
  return out.map(({ habitId, date }) => ({ habitId, date }));
}

export function habitStats(data: AppData, h: Habit, today: DateKey): HabitStats {
  const { backfillDays, anchorThreshold, upgradeThreshold } = data.settings;
  const { checkIns } = data;
  const state = rhythm(h, checkIns, today, backfillDays);
  const upgrade = upgradeEligibility(h, checkIns, today, upgradeThreshold, backfillDays);
  const recentFeel = recentFeels(h, checkIns, today);
  const signal = feelSignal(recentFeel);
  const feel: HabitStats['feel'] = signal === undefined ? { recent: recentFeel } : { recent: recentFeel, signal };
  return {
    today: todayState(h, checkIns, today),
    rhythm: state,
    totalReps: totalReps(h.id, checkIns),
    recent: recent(h, checkIns, today, backfillDays),
    recoveries: recoveries(h, checkIns, today, backfillDays),
    canAnchor: canAnchor(h, checkIns, today, anchorThreshold, backfillDays),
    upgrade,
    feel,
    advice: levelAdvice(h, { rhythm: state, upgrade, feel }, upgradeThreshold),
  };
}
