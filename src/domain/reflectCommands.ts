import { DomainError } from './errors';
import { FEELS } from './feel';
import { isMondayKey, isReviewable, reviewNote, reviewWeek } from './review';
import { checkInKey, getCheckIn } from './rhythm';
import { latestRun, snapshotEntries } from './scorecardRuns';
import { addDays, isDateKey, isLoggable } from './time';
import type { CheckIn, Command, DateKey, Feel, Id, ScorecardRun, WeeklyReview } from './types';

// v1.2 commands (SPEC §14.6 Commands), re-exported from commands.ts. Same rules as every command:
// pure, no rev bump, a no-op returns `data` itself, DomainError on invalid input. None of them takes
// an undoLabel: the feel toast extends the check-off's snapshot with apply's `extendUndo` instead.

export interface SetFeelInput {
  habitId: Id;
  date: DateKey;
  /** null clears `feel` and keeps `feelAsked`. */
  feel: Feel | null;
}

export interface RecordWeeklyReviewInput {
  week: DateKey; // Monday of the reviewed week
  /** undefined keeps the stored text; empty or whitespace clears it. Trimmed, capped at REVIEW_TEXT_MAX. */
  helped?: string;
  hard?: string;
  next?: string;
}

export interface DismissWeeklyReviewInput {
  week: DateKey;
}

const invalid = (reason: string): DomainError => new DomainError('INVALID_INPUT', { reason });

type DoneCheckIn = Extract<CheckIn, { status: 'done' }>;

/** The loggable day's check-in must be done. Same value -> no-op.
 *  NOT_FOUND {habitId}; DATE_NOT_LOGGABLE; INVALID_INPUT {reason: 'notDone'} or {reason: 'feel'}. */
export const setFeel: Command<SetFeelInput> = (data, input, ctx) => {
  const { habitId, date, feel } = input;
  if (!data.habits[habitId]) throw new DomainError('NOT_FOUND', { habitId });
  if (!isDateKey(date) || !isLoggable(date, ctx.today, data.settings.backfillDays)) {
    throw new DomainError('DATE_NOT_LOGGABLE', { date, today: ctx.today });
  }
  if (feel !== null && !FEELS.includes(feel)) throw invalid('feel');
  const c = getCheckIn(data.checkIns, habitId, date);
  if (c?.status !== 'done') throw invalid('notDone');
  if ((c.feel ?? null) === feel) return data;
  const next: DoneCheckIn = { ...c };
  if (feel === null) delete next.feel;
  else next.feel = feel;
  return { ...data, checkIns: { ...data.checkIns, [checkInKey(habitId, date)]: next } };
};

const NOTE_FIELDS = ['helped', 'hard', 'next'] as const;

/** Upserts weeklyReviews[week] with at = ctx.now.
 *  INVALID_INPUT {reason: 'week'} when week is not a Monday or is after reviewWeek(today);
 *  INVALID_INPUT {reason: 'notReviewable'} when no record exists and week is neither the reviewable
 *  review week of today nor that of yesterday. Saving the same notes again is a no-op, so `at` stays
 *  the last real save. */
export const recordWeeklyReview: Command<RecordWeeklyReviewInput> = (data, input, ctx) => {
  const { week } = input;
  const current = reviewWeek(ctx.today);
  if (!isMondayKey(week) || week > current) throw invalid('week');
  const saved = data.weeklyReviews[week];
  // R1 keeps the week it opened on, so one logical day of grace lets an R1 left open across the
  // Saturday -> Sunday rollover save it. reviewWeek(yesterday) differs from today's only on a Sunday,
  // and the mount guard still never opens that week again.
  const open = week === current || week === reviewWeek(addDays(ctx.today, -1));
  if (!saved && (!open || !isReviewable(data, week))) throw invalid('notReviewable');

  const next: WeeklyReview = { week, at: ctx.now };
  for (const field of NOTE_FIELDS) {
    const given = input[field];
    const text = given === undefined ? saved?.[field] : reviewNote(given);
    if (text !== undefined) next[field] = text;
  }
  if (saved && NOTE_FIELDS.every((f) => saved[f] === next[f])) return data;
  return { ...data, weeklyReviews: { ...data.weeklyReviews, [week]: next } };
};

/** progress.reviewDismissedWeek = week (no-op when equal). INVALID_INPUT {reason: 'week'} when not a Monday. */
export const dismissWeeklyReview: Command<DismissWeeklyReviewInput> = (data, { week }) => {
  if (!isMondayKey(week)) throw invalid('week');
  if (data.progress.reviewDismissedWeek === week) return data;
  return { ...data, progress: { ...data.progress, reviewDismissedWeek: week } };
};

/** Snapshots the current day: kind 'baseline' when no run exists, else 'rerun'; on = ctx.today,
 *  at = ctx.now, id = ctx.newId(). A latest 'rerun' recorded today is replaced in place and keeps its
 *  id, so callers read the id back with latestRun(next).id. INVALID_INPUT {reason: 'empty'} when there
 *  is no non-bookend entry. */
export const recordScorecardRun: Command<Record<string, never>> = (data, _input, ctx) => {
  const entries = snapshotEntries(data);
  if (!entries.some((e) => e.role === undefined)) throw invalid('empty');
  const latest = latestRun(data);
  // A second pass on the same day replaces the first: one day, one picture of it.
  const run: ScorecardRun =
    latest?.kind === 'rerun' && latest.on === ctx.today
      ? { ...latest, at: ctx.now, entries }
      : { id: ctx.newId(), kind: latest ? 'rerun' : 'baseline', on: ctx.today, at: ctx.now, entries };
  return { ...data, scorecardRuns: { ...data.scorecardRuns, [run.id]: run } };
};
