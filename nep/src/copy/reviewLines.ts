import type { Feel, HabitWeek, WeekHabitRow, WeekSummary } from '../domain/types';
import { slipNotesLine } from './sentences';
import { vi } from './vi';

// Sentence builders for the v1.2 reflection lines (SPEC §14.7 "copy/reviewLines.ts"), linted in
// copy.test.ts over samples that cover every branch. Plain sentences only: no weekly total, no
// "n trong 7", no percentage, and each sentence ends with exactly one full stop.

type PlanWeek = WeekSummary['plans'][number];

/** What planWeekLine reads from a WeekSummary plan row. */
export type PlanWeekFacts = Pick<PlanWeek, 'avoided' | 'notes' | 'logged' | 'reviewDue' | 'checkDue'>;

/** domain/feel FEELS; copy/ imports only types from domain (architecture §2). */
const FEEL_ORDER: readonly Feel[] = ['light', 'right', 'heavy'];

/** A piece that is not already a sentence gets its full stop, so a piece that is one never ends "..". */
const sentence = (s: string) => (/[.!?…]$/u.test(s) ? s : `${s}.`);

/** Counts per feel in FEELS order (light, right, heavy), non-zero ones joined with ", " through
 *  vi.habit.feel.count(spoken, n): "nhẹ quá 2 lần, vừa sức 1 lần". Spliced into vi.habit.feel.recent. */
export function recentFeelsText(recent: readonly Feel[]): string {
  const f = vi.habit.feel;
  return FEEL_ORDER.map((feel) => ({ feel, n: recent.filter((x) => x === feel).length }))
    .filter(({ n }) => n > 0)
    .map(({ feel, n }) => f.count(f.spoken[feel], n))
    .join(', ');
}

/** Sentence 1 of habitWeekLine once the week is neither paused nor missed twice. */
function weekSentence(week: HabitWeek): string {
  const h = vi.review.habit;
  if (week.state === 'noSchedule') return h.noSchedule;
  if (week.done > 0) return h.done(week.done);
  if (week.considered > 0) return h.none;
  if (week.skipped > 0) return week.unconfirmed > 0 ? h.restedPart : h.rested;
  // Every past scheduled day has a status, so a counted week with nothing to count has today as its
  // only scheduled day, still open.
  return week.unconfirmed > 0 ? h.unlogged : h.onlyToday;
}

/** At most two sentences joined with " " (vi.review.habit). Sentence 1, the first that applies:
 *  paused, nowMissedTwice, noSchedule, done(n) when done > 0, none when considered > 0, rested when
 *  rest days were logged (restedPart while some days are unanswered), unlogged, else onlyToday.
 *  Sentence 2 (never after paused or nowMissedTwice): adviceCue for a cue advice, else recovered(n)
 *  when n > 0. Upgrade and shrink advice are the button under the row, never text. */
export function habitWeekLine(row: Pick<WeekHabitRow, 'week' | 'rhythm' | 'advice'>): string {
  const h = vi.review.habit;
  const { week, rhythm, advice } = row;
  // While the habit is missed twice, the amber advice is the only one (SPEC §14.1).
  if (week.state === 'paused') return h.paused;
  if (rhythm === 'missedTwice') return h.nowMissedTwice;
  const first = weekSentence(week);
  const second = advice?.kind === 'cue' ? h.adviceCue : week.recoveries > 0 ? h.recovered(week.recoveries) : undefined;
  return second === undefined ? first : `${first} ${second}`;
}

/** Joined with " ", leaving out what does not apply: avoided(n) when n > 0; the slip notes line
 *  ("Lúc lỡ làm: …."); breakPlan.row.check, else breakPlan.row.review, each as a sentence. When none
 *  applies, vi.review.plan.logged for a week with events (slips with no note), else vi.review.plan.quiet.
 *  Slip counts never appear: the cue notes are the useful part (SPEC §14.1). */
export function planWeekLine(p: PlanWeekFacts): string {
  const row = vi.breakPlan.row;
  const parts = [
    p.avoided > 0 ? vi.review.plan.avoided(p.avoided) : '',
    // The notes are the user's words: slipNotesLine drops their own trailing punctuation.
    slipNotesLine(p.notes),
    p.checkDue ? sentence(row.check) : p.reviewDue ? sentence(row.review) : '',
  ].filter((s) => s !== '');
  if (parts.length > 0) return parts.join(' ');
  return p.logged ? vi.review.plan.logged : vi.review.plan.quiet;
}
