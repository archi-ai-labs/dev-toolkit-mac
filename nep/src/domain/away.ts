import { dayStatus } from './rhythm';
import { isPaused } from './schedule';
import { addDays } from './time';
import type { AppData, DateKey, Habit } from './types';

// Coming back after days away (SPEC §4 T1 "Away"): one answer for the whole stretch instead of a
// question per habit per day. The days become a pause in the past, so they count neither as done nor
// as missed, and the rhythm does not show "missed twice" for days nobody could log.

/** Fewer silent days than this are left to the per-day card. */
export const AWAY_MIN_DAYS = 3;
/** How far back a stretch is looked for: as far as the rhythm ever walks (rhythm.ts MAX_WALK), so
 *  marking it away leaves no older silent day for "missed twice" to land on. */
const AWAY_MAX_DAYS = 3660;

export interface AwaySpan {
  from: DateKey;
  /** Exclusive: today, the day the user came back. */
  to: DateKey;
  days: number;
}

const awayHabits = (data: AppData, today: DateKey): Habit[] =>
  Object.values(data.habits).filter((h) => h.lifecycle === 'active' && !isPaused(h, today));

/**
 * The silent days just before today, when there are at least AWAY_MIN_DAYS of them and one of them
 * still waits for an answer (or already counts as missed) for some habit; null otherwise.
 * - A day is silent when nothing was logged on it: no check-in of any habit and no avoided or slip of
 *   any plan. One tap anywhere that day means the user was there.
 * - A day already paused for every habit is accounted for and ends the stretch, so the day after
 *   "Tôi đi vắng" does not count the stretch again.
 * - The stretch starts no earlier than the first active habit's start date.
 */
export function awaySpan(data: AppData, today: DateKey): AwaySpan | null {
  const habits = awayHabits(data, today);
  if (habits.length === 0) return null;
  const logged = new Set<DateKey>();
  for (const c of Object.values(data.checkIns)) logged.add(c.date);
  for (const p of Object.values(data.breakPlans)) for (const e of p.events) logged.add(e.date);
  const earliest = habits.reduce((m, h) => (h.startDate < m ? h.startDate : m), habits[0]?.startDate ?? today);

  const days: DateKey[] = [];
  const accounted = (d: DateKey) => habits.every((h) => isPaused(h, d));
  for (
    let d = addDays(today, -1);
    days.length < AWAY_MAX_DAYS && d >= earliest && !logged.has(d) && !accounted(d);
    d = addDays(d, -1)
  ) {
    days.push(d);
  }
  const from = days.at(-1);
  if (from === undefined || days.length < AWAY_MIN_DAYS) return null;
  const { backfillDays } = data.settings;
  const open = habits.some((h) =>
    days.some((d) => {
      const s = dayStatus(h, data.checkIns, d, today, backfillDays);
      return s === 'unconfirmed' || s === 'implicitMiss';
    }),
  );
  return open ? { from, to: today, days: days.length } : null;
}

type Pause = Habit['pauses'][number];

/** `pauses` with [from, to) added: overlapping and touching closed pauses join into one, so marking
 *  the same stretch twice changes nothing. An open pause stays last and is never joined. */
export function withPause(pauses: readonly Pause[], from: DateKey, to: DateKey): Pause[] {
  const closed = pauses.filter((p): p is Required<Pause> => p.to !== undefined);
  const open = pauses.filter((p) => p.to === undefined);
  const sorted = [...closed, { from, to }].sort((a, b) => (a.from < b.from ? -1 : a.from > b.from ? 1 : 0));
  const merged: Required<Pause>[] = [];
  for (const p of sorted) {
    const last = merged.at(-1);
    if (last && p.from <= last.to) {
      if (p.to > last.to) merged[merged.length - 1] = { from: last.from, to: p.to };
    } else merged.push({ ...p });
  }
  return [...merged, ...open];
}
