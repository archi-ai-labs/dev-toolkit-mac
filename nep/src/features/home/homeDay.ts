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
  /** The first one still to come: drawn stronger. */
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

/** More habits than this and the list shortens: one line each, the far ends folded (HomeScreen). */
export const SHORT_OVER = 8;
const LATE_SHOWN = 3;
const NEXT_SHOWN = 3;

/** What a long list shows at once and what it folds. The late ones nearest to now stay, the earlier fold above them;
 *  the next one and a few after it stay, the later fold below. A fold hides two or more, never one. */
export function shorten<T>(late: readonly T[], upcoming: readonly T[]): { early: T[]; late: T[]; upcoming: T[]; later: T[] } {
  const cut = late.length > LATE_SHOWN + 1 ? late.length - LATE_SHOWN : 0;
  const end = upcoming.length > NEXT_SHOWN + 2 ? NEXT_SHOWN + 1 : upcoming.length;
  return { early: late.slice(0, cut), late: late.slice(cut), upcoming: upcoming.slice(0, end), later: upcoming.slice(end) };
}

export type TimedHabit = HomeHabit & { timeMin: Minute };
/** One mark on the dial: a habit, or three and more of one kind that share an hour. */
export interface DialMark {
  kind: 'late' | 'next' | 'upcoming' | 'done';
  habits: TimedHabit[];
  /** Where it stands, in minutes after the day starts. */
  at: number;
}

/** The marks need this many minutes of the circle: 24 px or more for one habit, 36 for a number. */
export const markRoom = (m: Pick<DialMark, 'habits'>) => (m.habits.length > 1 ? 84 : 56);
const DAY = 24 * 60;

/** Today's marks by the clock. Late, coming and done ones never share a mark, and the next one is always its own.
 *  When the circle would be too full, more of them share, so none is left out. */
export function dialMarks(day: HomeDay, dayStartMin: Minute): DialMark[] {
  const timed = (list: readonly HomeHabit[]) => list.filter((h): h is TimedHabit => h.timeMin !== undefined);
  const rel = (h: TimedHabit) => dayRel(h.timeMin, dayStartMin);
  const next = timed(day.upcoming).filter((h) => h.habit.id === day.next);
  const kinds: [DialMark['kind'], TimedHabit[]][] = [
    ['late', timed(day.late)],
    ['next', next],
    ['upcoming', timed(day.upcoming).filter((h) => h.habit.id !== day.next)],
    ['done', timed(day.done)],
  ];
  const within = (span: number) =>
    kinds
      .flatMap(([kind, list]) => {
        const marks: DialMark[] = [];
        for (let i = 0; i < list.length; ) {
          const first = rel(list[i]!);
          const same = list.slice(i).filter((h) => rel(h) - first <= span);
          const habits = same.length > 2 ? same : list.slice(i, i + 1);
          marks.push({ kind, habits, at: (first + rel(habits.at(-1)!)) / 2 });
          i += habits.length;
        }
        return marks;
      })
      .sort((a, b) => a.at - b.at);
  for (let span = 60; ; span *= 1.5) {
    const marks = within(span);
    if (span > DAY || marks.reduce((sum, m) => sum + markRoom(m), 0) <= DAY) return marks;
  }
}

/** Moves marks apart along a line so each has its `rooms` to itself, keeping their order and staying inside lo…hi. A
 *  crowd opens round its own middle, so no mark ends up far from its hour. */
export function spread(xs: readonly number[], rooms: number | readonly number[], lo: number, hi: number): number[] {
  const room = (i: number) => (typeof rooms === 'number' ? rooms : (rooms[i] ?? 0));
  // How far each is from the first when they all touch.
  const off: number[] = [];
  xs.forEach((_, i) => off.push(i === 0 ? 0 : off[i - 1]! + (room(i - 1) + room(i)) / 2));
  // With that taken off, "far enough apart" is "never falling": neighbours that fall share their mean.
  const runs: { sum: number; n: number }[] = [];
  xs.forEach((x, i) => {
    let run = { sum: x - off[i]!, n: 1 };
    for (let last = runs.at(-1); last && last.sum / last.n > run.sum / run.n; last = runs.at(-1)) {
      run = { sum: run.sum + last.sum, n: run.n + last.n };
      runs.pop();
    }
    runs.push(run);
  });
  const last = hi - (off.at(-1) ?? 0);
  return runs.flatMap((r) => Array<number>(r.n).fill(Math.max(lo, Math.min(last, r.sum / r.n)))).map((x, i) => x + off[i]!);
}
