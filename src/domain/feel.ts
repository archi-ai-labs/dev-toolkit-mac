import { getCheckIn, todayState } from './rhythm';
import { currentLevel } from './schedule';
import { addDays, diffDays, maxDateKey } from './time';
import type { AppData, CheckIn, CheckIns, DateKey, Feel, Habit, HabitStats, Id, LevelAdvice, Settings } from './types';

// Goldilocks feel rating (SPEC §14.6 feel). Advice, never automation: a feel only changes which Mức
// line and button show, never a level, and never makes an upgrade eligible sooner.
// rhythm.habitStats imports this module back. Nothing here runs at import time, so the cycle is safe.

/** At most one ask per habit in this many days (counted back from today, today excluded). */
export const FEEL_ASK_EVERY_DAYS = 7;
/** A habit is not asked about in its first this many days, counted from its start date whatever its
 *  level: day-1 answers are "Nhẹ quá". */
export const FEEL_ASK_MIN_DAYS = 7;
/** recentFeels looks back over today − 27 … today. */
export const FEEL_WINDOW_DAYS = 28;
/** This many newest feels, all 'light', make the 'light' signal. */
export const FEEL_LIGHT_COUNT = 2;

/** Display order everywhere: Nhẹ quá, Vừa sức, Nặng quá. */
export const FEELS: readonly Feel[] = ['light', 'right', 'heavy'];

/** The feel on that day's check-in when it is done; undefined otherwise. */
export function feelOn(checkIns: CheckIns, habitId: Id, date: DateKey): Feel | undefined {
  const c = getCheckIn(checkIns, habitId, date);
  return c?.status === 'done' ? c.feel : undefined;
}

type DoneCheckIn = Extract<CheckIn, { status: 'done' }>;

/** The done check-in of `habitId` on `date`, if any. */
function doneOn(checkIns: CheckIns, habitId: Id, date: DateKey): DoneCheckIn | undefined {
  const c = getCheckIn(checkIns, habitId, date);
  return c?.status === 'done' ? c : undefined;
}

/** Done check-ins of `h` with a feel, dated in [max(currentLevel(h, today).from, today − 27), today],
 *  newest first, at most `n`. */
export function recentFeels(h: Habit, checkIns: CheckIns, today: DateKey, n = 3): Feel[] {
  // A feel is about the bar it was given for, so a level change starts the list again.
  const floor = maxDateKey(currentLevel(h, today).from, addDays(today, -(FEEL_WINDOW_DAYS - 1)));
  const out: Feel[] = [];
  for (let d = today; d >= floor && out.length < n; d = addDays(d, -1)) {
    const feel = doneOn(checkIns, h.id, d)?.feel;
    if (feel) out.push(feel);
  }
  return out;
}

/** recent[0] === 'heavy' -> 'heavy'; the FEEL_LIGHT_COUNT newest exist and are all 'light' -> 'light'. */
export function feelSignal(recent: readonly Feel[]): 'light' | 'heavy' | undefined {
  if (recent[0] === 'heavy') return 'heavy';
  const newest = recent.slice(0, FEEL_LIGHT_COUNT);
  return newest.length === FEEL_LIGHT_COUNT && newest.every((f) => f === 'light') ? 'light' : undefined;
}

/** SPEC §14.6 rules 1–5, in order:
 *  1. not active, or missedTwice -> null (the amber block is the only advice);
 *  2. heavy -> shrink;
 *  3. upgrade eligible -> upgrade ('light' when the signal is light, else 'steady');
 *  4. light with a full window (considered >= th.window) and done < th.minDone -> cue;
 *  5. else null. */
export function levelAdvice(
  h: Habit,
  s: Pick<HabitStats, 'rhythm' | 'upgrade' | 'feel'>,
  th: Settings['upgradeThreshold'],
): LevelAdvice | null {
  if (h.lifecycle !== 'active' || s.rhythm.state === 'missedTwice') return null;
  const signal = s.feel.signal;
  if (signal === 'heavy') return { kind: 'shrink' };
  if (s.upgrade.eligible) {
    return { kind: 'upgrade', reason: signal === 'light' ? 'light' : 'steady', done: s.upgrade.done, window: s.upgrade.window };
  }
  // Light but still missed over a full window: the cue is unclear, the bar is not too high.
  if (signal === 'light' && s.upgrade.considered >= th.window && s.upgrade.done < th.minDone) return { kind: 'cue' };
  return null;
}

/** True when a check-off of `h` today should ask how the level felt: active and pending today; past the
 *  habit's first FEEL_ASK_MIN_DAYS days; no done check-in of h in
 *  [max(level.from, today − (FEEL_ASK_EVERY_DAYS − 1)), today) has feel or feelAsked; and nothing was
 *  asked today (one ask a day): progress.feelAskedOn is not today and no done check-in dated today has
 *  feelAsked. */
export function feelAskDue(data: AppData, h: Habit, today: DateKey): boolean {
  const { checkIns } = data;
  if (h.lifecycle !== 'active' || todayState(h, checkIns, today) !== 'pending') return false;
  // By the habit's age, not the level's: a shrink in the first week starts a new level, not a new habit.
  if (diffDays(today, h.startDate) < FEEL_ASK_MIN_DAYS) return false;
  const level = currentLevel(h, today);
  const floor = maxDateKey(level.from, addDays(today, -(FEEL_ASK_EVERY_DAYS - 1)));
  for (let d = addDays(today, -1); d >= floor; d = addDays(d, -1)) {
    const c = doneOn(checkIns, h.id, d);
    if (c && (c.feel !== undefined || c.feelAsked)) return false;
  }
  // The day mark outlives a level change, which clears feelAsked from the asked habit's check-in.
  if (data.progress.feelAskedOn === today) return false;
  return !Object.values(checkIns).some((c) => c.date === today && c.status === 'done' && c.feelAsked);
}
