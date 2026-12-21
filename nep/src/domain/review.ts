import { isLive, reviewDue, slipCheckDue } from './breakPlan';
import { dayStatus, getCheckIn, habitStatsFor, pendingConfirmations } from './rhythm';
import { isPaused, isScheduled, scheduleDays, scheduleOn } from './schedule';
import { sortedEntries } from './scorecard';
import { latestRun, rerunDue, runsInOrder } from './scorecardRuns';
import { addDays, dayRel, diffDays, isDateKey, minDateKey, weekdayOf, weekStart } from './time';
import type {
  AppData,
  CheckIns,
  DateKey,
  DayStatus,
  Habit,
  HabitWeek,
  Id,
  Identity,
  Minute,
  ScorecardRun,
  WeekSummary,
  WeeklyReview,
} from './types';
import { habitsInDayOrder, votesByIdentity } from './votes';

// Nhìn lại tuần (SPEC §14.2, §14.6 review). Reads only AppData and the today / nowMin passed in.
// A week runs Monday to Sunday in logical days and is named by its Monday. Reflection, not a report
// card: nothing here totals a week, compares weeks or keeps a past week's numbers.

/** Friday, counted from Monday: a week is reviewable once something started by then (3+ days of data). */
export const REVIEW_LAST_START_OFFSET = 4;
/** Slip cue notes quoted per plan on R1. */
export const REVIEW_NOTES_MAX = 3;
/** The Sunday offer shows from 17:00 (dayRel against settings.dayStartMin). */
export const REVIEW_SUNDAY_FROM_MIN = 1020;
/** Each R1 note is trimmed and capped at this many characters. */
export const REVIEW_TEXT_MAX = 200;

/** recoveries may look this far back before the week for the miss a done day recovered from. */
const RECOVERY_LOOKBACK_DAYS = 60;

/** A "Các lần trước" row on Bản thân: a saved week with a note, or a run that has a predecessor. */
export type ReflectHistoryItem = { kind: 'week'; review: WeeklyReview } | { kind: 'run'; run: ScorecardRun };

const compareText = (a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0);

/** A note as stored: trimmed, at most REVIEW_TEXT_MAX characters (code points, so an emoji is never
 *  cut in half), undefined when empty. Shared by recordWeeklyReview and the validator. */
export function reviewNote(s: string): string | undefined {
  const t = Array.from(s.trim()).slice(0, REVIEW_TEXT_MAX).join('').trimEnd();
  return t === '' ? undefined : t;
}

/** A real Monday DateKey: the only way a week is named. */
export const isMondayKey = (s: unknown): s is DateKey => isDateKey(s) && weekStart(s) === s;

/** The week R1 is about: this week on a logical Sunday (weekStart(today)), otherwise last week
 *  (addDays(weekStart(today), −7)). */
export function reviewWeek(today: DateKey): DateKey {
  return weekdayOf(today) === 0 ? weekStart(today) : addDays(weekStart(today), -7);
}

/** from = week; to = min(addDays(week, 6), today); includesToday = to === today. */
export function weekRange(week: DateKey, today: DateKey): { from: DateKey; to: DateKey; includesToday: boolean } {
  const to = minDateKey(addDays(week, 6), today);
  return { from: week, to, includesToday: to === today };
}

/** Onboarding done, and a non-retired habit or a live plan with startDate <= addDays(week, 4). */
export function isReviewable(data: AppData, week: DateKey): boolean {
  if (data.progress.onboardingStep !== 'done') return false;
  const lastStart = addDays(week, REVIEW_LAST_START_OFFSET);
  return (
    Object.values(data.habits).some((h) => h.lifecycle !== 'retired' && h.startDate <= lastStart) ||
    Object.values(data.breakPlans).some((p) => isLive(p) && p.startDate <= lastStart)
  );
}

/** The Ngày foot offer: onboarding done; a logical Sunday from REVIEW_SUNDAY_FROM_MIN, or a logical
 *  Monday; the review week is reviewable, unsaved and not progress.reviewDismissedWeek. */
export function reviewOffered(data: AppData, today: DateKey, nowMin: Minute): boolean {
  if (data.progress.onboardingStep !== 'done') return false;
  const ds = data.settings.dayStartMin;
  const weekday = weekdayOf(today);
  const inWindow = (weekday === 0 && dayRel(nowMin, ds) >= dayRel(REVIEW_SUNDAY_FROM_MIN, ds)) || weekday === 1;
  const week = reviewWeek(today);
  return inWindow && isReviewable(data, week) && !data.weeklyReviews[week] && data.progress.reviewDismissedWeek !== week;
}

/** helped || hard || next. */
export function hasNotes(r: WeeklyReview): boolean {
  return !!(r.helped || r.hard || r.next);
}

/** R1 may open `week`: it is the current review week and reviewable (full mode), or it has a saved
 *  review with a note (notes mode). */
export function canOpenReview(data: AppData, week: DateKey, today: DateKey): boolean {
  if (week === reviewWeek(today) && isReviewable(data, week)) return true;
  const saved = data.weeklyReviews[week];
  return !!saved && hasNotes(saved);
}

const isMiss = (s: DayStatus) => s === 'missed' || s === 'implicitMiss';
const isConsidered = (s: DayStatus) => s === 'done' || isMiss(s);

/** One habit over weekRange(week, today). Past days use dayStatus; today counts only once it is a
 *  scheduled done or rest day (today is never a miss). Recoveries may look back before `from` (at most
 *  60 days). */
export function weekHabit(h: Habit, checkIns: CheckIns, week: DateKey, today: DateKey, backfillDays: number): HabitWeek {
  const { from, to } = weekRange(week, today);
  const statusOn = (d: DateKey): DayStatus => {
    if (d < today) return dayStatus(h, checkIns, d, today, backfillDays);
    const s = isScheduled(h, d) ? getCheckIn(checkIns, h.id, d)?.status : undefined;
    return s === 'done' || s === 'skipped' ? s : 'notCounted';
  };
  const days: { date: DateKey; status: DayStatus }[] = [];
  for (let d = from; d <= to; d = addDays(d, 1)) days.push({ date: d, status: statusOn(d) });

  const count = (test: (s: DayStatus) => boolean) => days.filter((d) => test(d.status)).length;
  const done = count((s) => s === 'done');
  const considered = count(isConsidered);
  const unconfirmed = count((s) => s === 'unconfirmed');
  const skipped = count((s) => s === 'skipped');

  // The considered day before a done day, which may lie before the week (a Sunday miss, then Monday).
  const previousConsidered = (d: DateKey): DayStatus | undefined => {
    for (let i = 1; i <= RECOVERY_LOOKBACK_DAYS; i++) {
      const s = statusOn(addDays(d, -i));
      if (isConsidered(s)) return s;
    }
    return undefined;
  };
  const recoveries = days.filter((d) => {
    if (d.status !== 'done') return false;
    const before = previousConsidered(d.date);
    return before !== undefined && isMiss(before);
  }).length;

  // A week of rest days, or one whose only scheduled day is today, still had a schedule. Days before
  // the start date are not the habit's yet, so a habit paused from the day it started is paused. So is
  // one paused on every day its schedule had, resumed on a day off (a weekdays habit back on Saturday).
  const live = days.filter((d) => d.date >= h.startDate);
  const wouldBe = live.filter((d) => scheduleDays(scheduleOn(h, d.date)).has(weekdayOf(d.date)));
  const allPaused = (list: typeof days) => list.length > 0 && list.every((d) => isPaused(h, d.date));
  const state =
    allPaused(live) || allPaused(wouldBe)
      ? 'paused'
      : days.some((d) => isScheduled(h, d.date))
        ? 'counted'
        : 'noSchedule';
  return { state, done, considered, unconfirmed, skipped, recoveries };
}

const byOrder = (a: Identity, b: Identity) => a.order - b.order || compareText(a.createdAt, b.createdAt) || compareText(a.id, b.id);

/** R1 full mode. Only called for week === reviewWeek(today). */
export function weekSummary(data: AppData, week: DateKey, today: DateKey): WeekSummary {
  const { from, to, includesToday } = weekRange(week, today);
  const { backfillDays } = data.settings;

  const statsOf = habitStatsFor(data, today);
  const rows = habitsInDayOrder(data)
    .filter((h) => h.startDate <= to)
    .map((habit) => {
      const stats = statsOf(habit);
      return {
        habit,
        week: weekHabit(habit, data.checkIns, week, today, backfillDays),
        rhythm: stats.rhythm.state,
        advice: stats.advice,
      };
    });

  // The order Bản thân lists them in: active identities, then archived ones.
  const ordered = Object.values(data.identities).sort(
    (a, b) => Number(a.archivedAt !== undefined) - Number(b.archivedAt !== undefined) || byOrder(a, b),
  );
  // One pass over the check-ins and one over the rows for every identity, not two scans per identity:
  // an import may hold 500 identities and tens of thousands of check-ins.
  const voted = votesByIdentity(data, to, diffDays(to, from) + 1);
  const rowsOf = new Map<Id, typeof rows>();
  for (const r of rows) {
    const list = rowsOf.get(r.habit.identityId);
    if (list) list.push(r);
    else rowsOf.set(r.habit.identityId, [r]);
  }
  const identities = ordered.flatMap((identity) => {
    const habits = rowsOf.get(identity.id) ?? [];
    const { total, strokes } = voted.get(identity.id) ?? { total: 0, strokes: [] };
    if (habits.length === 0 && strokes.length === 0) return [];
    return [{ identity, total, added: strokes.length, strokes, habits }];
  });

  const inRange = (d: DateKey) => d >= from && d <= to;
  const entryRank = new Map(sortedEntries(data.entries).map((e, i) => [e.id, i]));
  const plans = Object.values(data.breakPlans)
    .filter((p) => isLive(p) && p.startDate <= to)
    .sort((a, b) => (entryRank.get(a.entryId) ?? Infinity) - (entryRank.get(b.entryId) ?? Infinity) || compareText(a.id, b.id))
    .flatMap((plan) => {
      const entry = data.entries[plan.entryId];
      if (!entry) return [];
      const events = plan.events.filter((e) => inRange(e.date));
      const notes = events
        .filter((e) => e.type === 'slip')
        .sort((a, b) => compareText(b.date, a.date) || compareText(b.at, a.at))
        .map((e) => e.cueNote?.trim() ?? '')
        .filter((n) => n !== '')
        .slice(0, REVIEW_NOTES_MAX);
      return [
        {
          plan,
          entry,
          avoided: events.filter((e) => e.type === 'avoided').length,
          notes,
          // A slip with no note still happened: say the week has events without counting slips.
          logged: events.length > 0,
          reviewDue: reviewDue(plan, today),
          checkDue: slipCheckDue(plan, entry, today),
        },
      ];
    });

  const lastNext = data.weeklyReviews[addDays(week, -7)]?.next;
  const lastRun = latestRun(data);
  return {
    week,
    from,
    to,
    includesToday,
    ...(lastNext ? { lastNext } : {}),
    pending: pendingConfirmations(data, today).filter((p) => inRange(p.date)),
    identities,
    plans,
    rerunDue: rerunDue(data, today),
    ...(lastRun ? { lastRun } : {}),
  };
}

/** Reviews with a note (by their Sunday, addDays(week, 6)) and runs with a predecessor (by `on`), newest
 *  first; on the same date the run comes first. The baseline is never a row. */
export function reflectHistory(data: AppData): ReflectHistoryItem[] {
  const rows: { date: DateKey; at: string; item: ReflectHistoryItem }[] = [
    ...Object.values(data.weeklyReviews)
      .filter(hasNotes)
      .map((review) => ({ date: addDays(review.week, 6), at: review.at, item: { kind: 'week' as const, review } })),
    ...runsInOrder(data)
      .slice(1)
      .map((run) => ({ date: run.on, at: run.at, item: { kind: 'run' as const, run } })),
  ];
  const rank = (r: (typeof rows)[number]) => (r.item.kind === 'run' ? 0 : 1);
  return rows
    .sort((a, b) => compareText(b.date, a.date) || rank(a) - rank(b) || compareText(b.at, a.at))
    .map((r) => r.item);
}
