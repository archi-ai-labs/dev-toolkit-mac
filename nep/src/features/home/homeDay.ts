import { addDays, dayRel, weekdayOf } from '../../domain/time';
import { dayStatus } from '../../domain/rhythm';
import { currentLevel } from '../../domain/schedule';
import type { AppData, DateKey, DayStatus, Habit, HabitStats, Id, Minute, TimelineItem, TodayState, Weekday } from '../../domain/types';

// Hôm nay's list, from the same day the timeline shows. Pure, so the grouping and the placing are testable.

/** 'late': its hour has gone by and it is not done. 'off': due today for no one (rest, pause, schedule). */
export type HomeKind = 'late' | 'upcoming' | 'done' | 'off';
export type WeekMark = 'done' | 'missed' | 'rest' | 'open' | 'off' | 'today';

export interface HomeHabit {
  habit: Habit;
  action: string;
  kind: HomeKind;
  state: TodayState;
  stats: HabitStats;
  timeMin?: Minute;
  /** Missing on a habit whose anchor cannot be resolved. */
  anchor?: { kind: 'action' | 'event' | 'habit'; label: string };
}

export interface HomeDay {
  late: HomeHabit[];
  upcoming: HomeHabit[];
  done: HomeHabit[];
  off: HomeHabit[];
  /** The first one still to come: drawn a little larger. */
  next?: Id;
}

function kindOf(state: TodayState, timeMin: Minute | undefined, nowMin: Minute, dayStartMin: Minute): HomeKind {
  if (state === 'done') return 'done';
  if (state !== 'pending') return 'off';
  // The same rule as the buddy's list (core today(): `past`).
  return timeMin !== undefined && dayRel(timeMin, dayStartMin) < dayRel(nowMin, dayStartMin) ? 'late' : 'upcoming';
}

/** Today's habits in four groups, each by the clock; one with no hour keeps its place in the day, after those. */
export function homeDay(items: readonly TimelineItem[], today: DateKey, nowMin: Minute, dayStartMin: Minute): HomeDay {
  const day: HomeDay = { late: [], upcoming: [], done: [], off: [] };
  const add = (habit: Habit, stats: HabitStats, timeMin: Minute | undefined, anchor: HomeHabit['anchor']) => {
    const kind = kindOf(stats.today, timeMin, nowMin, dayStartMin);
    day[kind].push({ habit, action: currentLevel(habit, today).text, kind, state: stats.today, stats, timeMin, anchor });
  };
  for (const it of items) {
    if (it.kind === 'habit') {
      add(it.habit, it.stats, it.timeMin, it.anchorLabel ? { kind: it.anchorKind, label: it.anchorLabel } : undefined);
    } else if (it.kind === 'orphans') {
      for (const o of it.habits) add(o.habit, o.stats, o.habit.timeMin, undefined);
    }
  }
  const at = (h: HomeHabit) => (h.timeMin === undefined ? Number.POSITIVE_INFINITY : dayRel(h.timeMin, dayStartMin));
  const byTime = (a: HomeHabit, b: HomeHabit) => (at(a) === at(b) ? 0 : at(a) - at(b));
  for (const g of [day.late, day.upcoming, day.done, day.off]) g.sort(byTime);
  day.next = day.upcoming[0]?.habit.id;
  return day;
}

const MARK: Record<DayStatus, WeekMark> = {
  done: 'done',
  missed: 'missed',
  implicitMiss: 'missed',
  skipped: 'rest',
  unconfirmed: 'open',
  notCounted: 'off',
};

/** The last seven days, today last: a week that starts six days ago is never mostly empty, as one that starts on
 *  Monday is on a Tuesday. */
export function lastSeven(data: AppData, h: HomeHabit, today: DateKey): { date: DateKey; weekday: Weekday; mark: WeekMark }[] {
  return [6, 5, 4, 3, 2, 1, 0].map((back) => {
    const date = addDays(today, -back);
    const mark =
      back > 0
        ? MARK[dayStatus(h.habit, data.checkIns, date, today, data.settings.backfillDays)]
        : h.state === 'done'
          ? 'done'
          : h.state === 'skipped'
            ? 'rest'
            : h.state === 'pending'
              ? 'today'
              : 'off';
    return { date, weekday: weekdayOf(date), mark };
  });
}

/** Moves marks apart along a line so each has `gap` to itself, keeping their order and staying inside lo…hi. A
 *  crowd opens round its own middle, so no mark ends up far from its hour. */
export function spread(xs: readonly number[], gap: number, lo: number, hi: number): number[] {
  // With i * gap taken off, "at least gap apart" is "never falling": neighbours that fall share their mean.
  const runs: { sum: number; n: number }[] = [];
  xs.forEach((x, i) => {
    let run = { sum: x - i * gap, n: 1 };
    for (let last = runs.at(-1); last && last.sum / last.n > run.sum / run.n; last = runs.at(-1)) {
      run = { sum: run.sum + last.sum, n: run.n + last.n };
      runs.pop();
    }
    runs.push(run);
  });
  const room = hi - (xs.length - 1) * gap;
  return runs.flatMap((r) => Array<number>(r.n).fill(Math.max(lo, Math.min(room, r.sum / r.n)))).map((x, i) => x + i * gap);
}
