import { describe, expect, it } from 'vitest';
import { dismissWeeklyReview, pauseHabit, resumeHabit } from './commands';
import {
  canOpenReview,
  hasNotes,
  isMondayKey,
  isReviewable,
  reflectHistory,
  reviewNote,
  reviewOffered,
  reviewWeek,
  weekHabit,
  weekRange,
  weekSummary,
} from './review';
import { habitStatsFor } from './rhythm';
import { avoidedEvent, checkIn, doneRange, habitIn, hm, makeCtx, makeData, makeEntry, makeHabit, makeIdentity, makePlan, NOW_ISO, sleep, slipEvent, wake } from './testFactories';
import { addDays, diffDays, logicalToday } from './time';
import type { AppData, CheckIn, CheckIns, DateKey, Habit, ScorecardRun, WeekSummary, WeeklyReview } from './types';
import { makeBackup, parseBackup } from './validation';
import { habitsInDayOrder, voteStrokes, votes } from './votes';

// The week of 12/10/2026 (T2) to 18/10 (CN), reviewed from Monday 19/10 on.
const MON = '2026-10-19';
const TUE = '2026-10-20';
const SAT = '2026-10-24';
const SUN = '2026-10-25';
const LAST_WEEK = '2026-10-12';
const THIS_WEEK = '2026-10-19';

const ins = (...list: CheckIn[]): CheckIns =>
  Object.fromEntries(list.map((c) => [`${c.habitId}|${c.date}`, c])) as CheckIns;

/** A finished onboarding with the given records (testFactories.makeData starts at 'welcome'). */
function done(init: Parameters<typeof makeData>[0] = {}, over: Partial<AppData> = {}): AppData {
  const data = makeData(init);
  return { ...data, progress: { ...data.progress, onboardingStep: 'done' }, ...over };
}

const daily = (id = 'h', startDate: DateKey = '2026-09-01', over: Partial<Habit> = {}) =>
  makeHabit({ id, startDate, ...over });

const review = (week: DateKey, notes: Partial<WeeklyReview> = {}): WeeklyReview => ({
  week,
  at: '2026-10-18T14:00:00.000Z',
  ...notes,
});

describe('reviewWeek', () => {
  it.each([
    [MON, LAST_WEEK],
    [TUE, LAST_WEEK],
    [SAT, LAST_WEEK],
    [SUN, THIS_WEEK],
  ])('on %s is the week of %s', (today, week) => {
    expect(reviewWeek(today)).toBe(week);
  });

  it('at 00:40 on a calendar Monday with the day starting at 04:00 it is still Sunday, so this week', () => {
    const today = logicalToday(new Date(2026, 9, 26, 0, 40), hm(4));
    expect(today).toBe(SUN);
    expect(reviewWeek(today)).toBe(THIS_WEEK);
  });
});

describe('weekRange', () => {
  it('ends on the Sunday of a past week', () => {
    expect(weekRange(LAST_WEEK, MON)).toEqual({ from: LAST_WEEK, to: '2026-10-18', includesToday: false });
  });

  it('ends today on that week’s own Sunday', () => {
    expect(weekRange(THIS_WEEK, SUN)).toEqual({ from: THIS_WEEK, to: SUN, includesToday: true });
  });
});

describe('isMondayKey and reviewNote', () => {
  it('names a week only by a real Monday', () => {
    expect(isMondayKey(LAST_WEEK)).toBe(true);
    expect(isMondayKey('2026-10-13')).toBe(false);
    expect(isMondayKey('2026-02-30')).toBe(false);
    expect(isMondayKey(20261012)).toBe(false);
  });

  it('trims, caps at 200 code points and empties to undefined', () => {
    expect(reviewNote('  Giãn cơ  ')).toBe('Giãn cơ');
    expect(reviewNote(' \n ')).toBeUndefined();
    expect(reviewNote('a'.repeat(201))).toBe('a'.repeat(200));
    // An emoji is two UTF-16 units but one character: never cut in half.
    expect(reviewNote('😀'.repeat(201))).toBe('😀'.repeat(200));
    expect(reviewNote(`${'a'.repeat(199)} b`)).toBe('a'.repeat(199));
  });
});

describe('isReviewable', () => {
  it('needs something started by the Friday of the week', () => {
    expect(isReviewable(done({ habits: [daily('h', '2026-10-16')] }), LAST_WEEK)).toBe(true);
    expect(isReviewable(done({ habits: [daily('h', '2026-10-17')] }), LAST_WEEK)).toBe(false);
  });

  it('counts a live plan alone, never a retired habit or an ended plan', () => {
    const minus = makeEntry({ id: 'minus', order: 3000, rating: '-' });
    const entries = [wake(), minus, sleep()];
    expect(isReviewable(done({ entries, plans: [makePlan({ id: 'p', startDate: '2026-10-10' })] }), LAST_WEEK)).toBe(true);
    expect(isReviewable(done({ entries, plans: [makePlan({ id: 'p', startDate: '2026-10-10', status: 'ended' })] }), LAST_WEEK)).toBe(false);
    expect(isReviewable(done({ habits: [daily('h', '2026-09-01', { lifecycle: 'retired' })] }), LAST_WEEK)).toBe(false);
    // A paused habit is still the user's habit: the week is about it too.
    expect(isReviewable(done({ habits: [daily('h', '2026-09-01', { lifecycle: 'paused', pauses: [{ from: '2026-10-01' }] })] }), LAST_WEEK)).toBe(true);
  });

  it('is false before onboarding is done', () => {
    expect(isReviewable(makeData({ habits: [daily()] }), LAST_WEEK)).toBe(false);
  });
});

describe('reviewOffered', () => {
  const data = done({ habits: [daily()] });

  it('shows on a logical Sunday from 17:00 and all of Monday, never on the other days', () => {
    expect(reviewOffered(data, SUN, hm(10))).toBe(false);
    expect(reviewOffered(data, SUN, hm(16, 59))).toBe(false);
    expect(reviewOffered(data, SUN, hm(17))).toBe(true);
    expect(reviewOffered(data, SUN, hm(18))).toBe(true);
    // 00:40 on the calendar Monday is still the logical Sunday (day start 04:00): after 17:00 by dayRel.
    expect(reviewOffered(data, SUN, hm(0, 40))).toBe(true);
    expect(reviewOffered(data, MON, hm(8))).toBe(true);
    expect(reviewOffered(data, MON, hm(23, 50))).toBe(true);
    expect(reviewOffered(data, TUE, hm(8))).toBe(false);
    expect(reviewOffered(data, SAT, hm(18))).toBe(false);
  });

  it('is hidden for the week after Để sau, and once the week is saved', () => {
    const dismissed = dismissWeeklyReview(data, { week: LAST_WEEK }, makeCtx({ today: MON }));
    expect(reviewOffered(dismissed, MON, hm(8))).toBe(false);
    const saved = { ...data, weeklyReviews: { [LAST_WEEK]: review(LAST_WEEK) } };
    expect(reviewOffered(saved, MON, hm(8))).toBe(false);
    // The next Sunday is about a new week, so it shows again.
    expect(reviewOffered(dismissed, SUN, hm(18))).toBe(true);
    expect(reviewOffered(saved, SUN, hm(18))).toBe(true);
  });

  it('needs a reviewable week and a finished onboarding', () => {
    expect(reviewOffered(done({ habits: [daily('h', '2026-10-17')] }), MON, hm(8))).toBe(false);
    expect(reviewOffered(makeData({ habits: [daily()] }), MON, hm(8))).toBe(false);
  });
});

describe('hasNotes and canOpenReview', () => {
  const data = done({ habits: [daily()] });
  const OLD = '2026-10-05';

  it('hasNotes is any of the three notes', () => {
    expect(hasNotes(review(OLD))).toBe(false);
    expect(hasNotes(review(OLD, { hard: 'Về muộn' }))).toBe(true);
    expect(hasNotes(review(OLD, { next: 'Giãn cơ' }))).toBe(true);
  });

  it('opens the current review week when it is reviewable', () => {
    expect(canOpenReview(data, LAST_WEEK, MON)).toBe(true);
    expect(canOpenReview(done({ habits: [daily('h', '2026-10-17')] }), LAST_WEEK, MON)).toBe(false);
  });

  it('opens an older week only when it was saved with a note', () => {
    expect(canOpenReview({ ...data, weeklyReviews: { [OLD]: review(OLD, { helped: 'Để sách sẵn' }) } }, OLD, MON)).toBe(true);
    expect(canOpenReview({ ...data, weeklyReviews: { [OLD]: review(OLD) } }, OLD, MON)).toBe(false);
    expect(canOpenReview(data, OLD, MON)).toBe(false);
    // Nor this week while it is still running (before its Sunday).
    expect(canOpenReview(data, THIS_WEEK, MON)).toBe(false);
  });
});

describe('weekHabit', () => {
  const BF = 7;

  it('counts a daily habit done all week', () => {
    // Started that Monday: nothing before the week to recover from.
    const h = daily('h', LAST_WEEK);
    expect(weekHabit(h, ins(...doneRange('h', LAST_WEEK, '2026-10-18')), LAST_WEEK, MON, BF)).toEqual({
      state: 'counted',
      done: 7,
      considered: 7,
      unconfirmed: 0,
      skipped: 0,
      recoveries: 0,
    });
  });

  it('a weekdays habit on a Sunday review: T7 and CN are not considered, and today counts only when done', () => {
    const h = daily('h', '2026-09-01', { schedules: [{ from: '2026-09-01', value: { kind: 'weekdays' } }] });
    const week = ins(...doneRange('h', THIS_WEEK, '2026-10-23'));
    expect(weekHabit(h, week, THIS_WEEK, SUN, BF)).toMatchObject({ state: 'counted', done: 5, considered: 5 });
    // A bonus rep on Sunday is a vote, not rhythm.
    expect(weekHabit(h, { ...week, ...ins(checkIn('h', SUN, 'done')) }, THIS_WEEK, SUN, BF)).toMatchObject({ done: 5, considered: 5 });
  });

  it('today pending on Sunday is not a miss; done, it counts', () => {
    const h = daily();
    const week = ins(...doneRange('h', THIS_WEEK, SAT));
    expect(weekHabit(h, week, THIS_WEEK, SUN, BF)).toMatchObject({ done: 6, considered: 6, unconfirmed: 0 });
    expect(weekHabit(h, { ...week, ...ins(checkIn('h', SUN, 'done')) }, THIS_WEEK, SUN, BF)).toMatchObject({ done: 7, considered: 7 });
  });

  it('counts unconfirmed days apart, and older unlogged days as misses', () => {
    const h = daily();
    const c = ins(...doneRange('h', LAST_WEEK, '2026-10-18', ['2026-10-16', '2026-10-17']));
    expect(weekHabit(h, c, LAST_WEEK, MON, BF)).toMatchObject({ done: 5, considered: 5, unconfirmed: 2 });
    // Seen from 26/10, the same two days are past the backfill window: implicit misses.
    expect(weekHabit(h, c, LAST_WEEK, '2026-10-26', BF)).toMatchObject({ done: 5, considered: 7, unconfirmed: 0 });
  });

  it('counts a recovery after a miss on the Sunday before the week, through a skipped day', () => {
    const h = daily();
    const c = ins(
      checkIn('h', '2026-10-10', 'missed'),
      checkIn('h', '2026-10-11', 'missed'),
      checkIn('h', '2026-10-12', 'done'),
      checkIn('h', '2026-10-13', 'missed'),
      checkIn('h', '2026-10-14', 'skipped'),
      ...doneRange('h', '2026-10-15', '2026-10-18'),
    );
    expect(weekHabit(h, c, LAST_WEEK, MON, BF)).toMatchObject({ done: 5, considered: 6, recoveries: 2 });
  });

  it('is paused when every day of the range is paused, counted after a mid-week pause', () => {
    const allWeek = daily('h', '2026-09-01', { lifecycle: 'paused', pauses: [{ from: '2026-10-10' }] });
    expect(weekHabit(allWeek, {}, LAST_WEEK, MON, BF)).toEqual({
      state: 'paused',
      done: 0,
      considered: 0,
      unconfirmed: 0,
      skipped: 0,
      recoveries: 0,
    });
    const midWeek = daily('h', '2026-09-01', { lifecycle: 'paused', pauses: [{ from: '2026-10-15' }] });
    expect(weekHabit(midWeek, ins(...doneRange('h', LAST_WEEK, '2026-10-14')), LAST_WEEK, MON, BF)).toMatchObject({
      state: 'counted',
      done: 3,
      considered: 3,
    });
  });

  it('is paused when every day from its start date on is paused (a habit paused the day it started)', () => {
    const h = daily('h', '2026-10-14', { lifecycle: 'paused', pauses: [{ from: '2026-10-14' }] });
    expect(weekHabit(h, {}, LAST_WEEK, MON, BF).state).toBe('paused');
  });

  it('a week of rest days still had a schedule: counted, with the rest days apart', () => {
    const h = daily();
    const rest: CheckIn[] = [];
    for (let i = 0; i < 7; i++) rest.push(checkIn('h', addDays(LAST_WEEK, i), 'skipped', 'sick'));
    expect(weekHabit(h, ins(...rest), LAST_WEEK, MON, BF)).toEqual({
      state: 'counted',
      done: 0,
      considered: 0,
      unconfirmed: 0,
      skipped: 7,
      recoveries: 0,
    });
    // Four rest days, three left unanswered.
    expect(weekHabit(h, ins(...rest.slice(0, 4)), LAST_WEEK, MON, BF)).toMatchObject({
      state: 'counted',
      considered: 0,
      unconfirmed: 3,
      skipped: 4,
    });
  });

  it('on the review Sunday, today counts as a rest day once logged so, never as a bonus skip', () => {
    const h = daily();
    const week = ins(...doneRange('h', THIS_WEEK, SAT));
    expect(weekHabit(h, { ...week, ...ins(checkIn('h', SUN, 'skipped', 'rest')) }, THIS_WEEK, SUN, BF)).toMatchObject({
      done: 6,
      skipped: 1,
    });
    const weekdays = daily('h', '2026-09-01', { schedules: [{ from: '2026-09-01', value: { kind: 'weekdays' } }] });
    expect(weekHabit(weekdays, ins(checkIn('h', SUN, 'skipped')), THIS_WEEK, SUN, BF)).toMatchObject({ skipped: 0 });
  });

  it('a week whose only scheduled day is today, still open, is counted with nothing to count yet', () => {
    const sundays = daily('h', '2026-09-01', { schedules: [{ from: '2026-09-01', value: { kind: 'custom', days: [0] } }] });
    expect(weekHabit(sundays, {}, THIS_WEEK, SUN, BF)).toEqual({
      state: 'counted',
      done: 0,
      considered: 0,
      unconfirmed: 0,
      skipped: 0,
      recoveries: 0,
    });
    // Paused all week and resumed today: today is the one scheduled day.
    const resumed = daily('h', '2026-09-01', { pauses: [{ from: '2026-10-10', to: SUN }] });
    expect(weekHabit(resumed, {}, THIS_WEEK, SUN, BF).state).toBe('counted');
  });

  it('is paused when every day its schedule had was paused, resumed on a day off', () => {
    const weekdays = daily('h', '2026-09-01', { schedules: [{ from: '2026-09-01', value: { kind: 'weekdays' } }] });
    const pausedBetween = (from: DateKey, back: DateKey) => {
      const paused = pauseHabit(makeData({ habits: [weekdays] }), { id: 'h' }, makeCtx({ today: from }));
      return habitIn(resumeHabit(paused, { id: 'h' }, makeCtx({ today: back })), 'h');
    };
    // Paused on Monday 12/10, back on Saturday 17/10: T2 to T6 were all paused.
    const backSaturday = pausedBetween(LAST_WEEK, '2026-10-17');
    expect(backSaturday.pauses).toEqual([{ from: LAST_WEEK, to: '2026-10-17' }]);
    expect(weekHabit(backSaturday, {}, LAST_WEEK, MON, BF).state).toBe('paused');
    // Paused from 10/10, back on the review Sunday 25/10: read that Sunday and the Monday after.
    const backSunday = pausedBetween('2026-10-10', SUN);
    expect(weekHabit(backSunday, {}, THIS_WEEK, SUN, BF).state).toBe('paused');
    expect(weekHabit(backSunday, {}, THIS_WEEK, '2026-10-26', BF).state).toBe('paused');
    // Mondays only, and that Monday paused.
    const mondays = daily('h', '2026-09-01', {
      schedules: [{ from: '2026-09-01', value: { kind: 'custom', days: [1] } }],
      pauses: [{ from: LAST_WEEK, to: '2026-10-13' }],
    });
    expect(weekHabit(mondays, {}, LAST_WEEK, MON, BF).state).toBe('paused');
  });

  it('has no schedule when no day of the range was counted', () => {
    // Mondays only, started on the Tuesday.
    const h = daily('h', '2026-10-13', { schedules: [{ from: '2026-10-13', value: { kind: 'custom', days: [1] } }] });
    expect(weekHabit(h, {}, LAST_WEEK, MON, BF)).toMatchObject({ state: 'noSchedule', considered: 0, unconfirmed: 0 });
    // Started after the week.
    expect(weekHabit(daily('h', MON), {}, LAST_WEEK, MON, BF).state).toBe('noSchedule');
  });
});

describe('weekSummary', () => {
  const minus = makeEntry({ id: 'minus', label: 'Xem YouTube', order: 3000, rating: '-' });
  const phone = makeEntry({ id: 'phone', label: 'Lướt điện thoại', order: 1500, rating: '-' });
  const entries = [wake(), phone, makeEntry({ id: 'e1', label: 'Pha cà phê', order: 2000, timeMin: hm(7) }), minus, sleep()];
  const identities = [
    makeIdentity({ id: 'read', statement: 'đọc sách', order: 1 }),
    makeIdentity({ id: 'old', statement: 'chạy bộ', order: 2, archivedAt: '2026-10-01T00:00:00.000Z' }),
    makeIdentity({ id: 'health', statement: 'giữ sức khỏe', order: 3 }),
    makeIdentity({ id: 'idle', statement: 'viết', order: 4 }),
  ];
  const read = daily('read-h', '2026-09-01', { identityId: 'read' });
  const chained = daily('read-2', '2026-09-01', { identityId: 'read', anchor: { type: 'habit', id: 'read-h' } });
  const run = daily('run-h', '2026-09-01', { identityId: 'old', anchor: { type: 'entry', id: 'minus' } });
  const retired = daily('gone-h', '2026-09-01', { identityId: 'health', lifecycle: 'retired', retiredAt: '2026-10-15T00:00:00.000Z' });
  const late = daily('late-h', '2026-10-21', { identityId: 'read' });
  const plan = makePlan({
    id: 'p',
    entryId: 'minus',
    startDate: '2026-10-08',
    events: [
      avoidedEvent('2026-10-11'),
      avoidedEvent('2026-10-12'),
      slipEvent('2026-10-13', 'mệt'),
      avoidedEvent('2026-10-14', 1),
      slipEvent('2026-10-15', '  '),
      slipEvent('2026-10-16', 'vừa ăn tối'),
      slipEvent('2026-10-17', 'chán'),
      slipEvent('2026-10-18', 'về muộn'),
      slipEvent('2026-10-19', 'hôm nay'),
    ],
  });
  const phonePlan = makePlan({ id: 'q', entryId: 'phone', startDate: '2026-10-19' });
  const checkIns = [
    ...doneRange('read-h', LAST_WEEK, '2026-10-19', ['2026-10-18', '2026-10-19']),
    ...doneRange('read-2', LAST_WEEK, '2026-10-17'),
    ...doneRange('run-h', LAST_WEEK, '2026-10-17'),
    ...doneRange('gone-h', LAST_WEEK, '2026-10-14'),
    checkIn('read-h', '2026-10-11', 'done'),
  ];
  const data = done(
    { entries, identities, habits: [read, chained, run, retired, late], checkIns, plans: [plan, phonePlan] },
    { weeklyReviews: { '2026-10-05': review('2026-10-05', { next: 'Đọc ngay sau cà phê' }) } },
  );
  const s = weekSummary(data, LAST_WEEK, TUE);

  it('describes the range', () => {
    expect(s).toMatchObject({ week: LAST_WEEK, from: LAST_WEEK, to: '2026-10-18', includesToday: false });
  });

  it('lists identities in Bản thân order, archived last, each with this week’s strokes only', () => {
    expect(s.identities.map((x) => x.identity.id)).toEqual(['read', 'health', 'old']);
    const r = s.identities[0];
    expect(r?.added).toBe(r?.strokes.length);
    // read-h: 12/10–17/10, read-2: 12/10–17/10; 11/10 is before the week.
    expect(r?.added).toBe(12);
    expect(r?.strokes.every((k) => k.date >= LAST_WEEK && k.date <= '2026-10-18')).toBe(true);
    expect(r?.total).toBe(13);
  });

  it('keeps a habit under an archived identity, and an identity whose only habit retired but still voted', () => {
    expect(s.identities.find((x) => x.identity.id === 'old')?.habits.map((h) => h.habit.id)).toEqual(['run-h']);
    const health = s.identities.find((x) => x.identity.id === 'health');
    expect(health).toMatchObject({ added: 3, habits: [] });
    // An identity with no habit and no vote this week is left out.
    expect(s.identities.find((x) => x.identity.id === 'idle')).toBeUndefined();
  });

  it('lists non-retired habits started by the end of the week, in day order, with current rhythm and advice', () => {
    expect(s.identities[0]?.habits.map((h) => h.habit.id)).toEqual(['read-h', 'read-2']);
    const row = s.identities[0]?.habits[0];
    expect(row?.week).toMatchObject({ done: 6, unconfirmed: 1 });
    expect(row?.rhythm).toBe('unconfirmed');
    expect(row?.advice).toBeNull();
    expect(s.identities.flatMap((x) => x.habits.map((h) => h.habit.id))).not.toContain('gone-h');
    expect(s.identities.flatMap((x) => x.habits.map((h) => h.habit.id))).not.toContain('late-h');
  });

  it('gives each live plan started by the end of the week its avoidances and up to three cue notes, newest first', () => {
    expect(s.plans.map((p) => p.plan.id)).toEqual(['p']);
    expect(s.plans[0]).toMatchObject({
      entry: { id: 'minus' },
      avoided: 2,
      notes: ['về muộn', 'chán', 'vừa ăn tối'],
      logged: true,
      reviewDue: true,
      checkDue: true,
    });
  });

  it('says a week had events, never how many, so slips with no note are not read as nothing', () => {
    const quiet = makePlan({ id: 'p', entryId: 'minus', startDate: '2026-10-01', events: [avoidedEvent('2026-10-11')] });
    const noteless = { ...quiet, events: [slipEvent('2026-10-13'), slipEvent('2026-10-16', ' ')] };
    const row = (p: typeof quiet) => weekSummary({ ...data, breakPlans: { p } }, LAST_WEEK, TUE).plans[0];
    expect(row(quiet)).toMatchObject({ avoided: 0, notes: [], logged: false });
    expect(row(noteless)).toMatchObject({ avoided: 0, notes: [], logged: true });
  });

  it('orders plans by their entry in the day', () => {
    const both = weekSummary(
      { ...data, breakPlans: { p: plan, q: { ...phonePlan, startDate: '2026-10-01' } } },
      LAST_WEEK,
      TUE,
    );
    expect(both.plans.map((p) => p.plan.id)).toEqual(['q', 'p']);
  });

  it('keeps only the unanswered days inside the week, in the backfill order', () => {
    // From Tuesday, 19/10 is unanswered too, but it is not in the week.
    expect(s.pending).toEqual([
      { habitId: 'read-h', date: '2026-10-18' },
      { habitId: 'read-2', date: '2026-10-18' },
      { habitId: 'run-h', date: '2026-10-18' },
    ]);
  });

  it('quotes last week’s "next" note, and says when the re-run is due', () => {
    expect(s.lastNext).toBe('Đọc ngay sau cà phê');
    expect(weekSummary(data, '2026-10-05', '2026-10-12').lastNext).toBeUndefined();
    expect(s.rerunDue).toBe(true);
    expect(s.lastRun).toBeUndefined();
  });

  it('shows the latest run and a current re-run as not due', () => {
    const at = '2026-10-10T13:00:00.000Z';
    const r: ScorecardRun = { id: 'r1', kind: 'baseline', on: '2026-10-10', at, entries: [{ id: 'e1', label: 'Pha cà phê', rating: null }] };
    const withRun = weekSummary({ ...data, scorecardRuns: { r1: r } }, LAST_WEEK, TUE);
    expect(withRun.lastRun).toEqual(r);
    expect(withRun.rerunDue).toBe(false);
  });

  it('gives every identity the votes, strokes and rows the per-identity scans gave it', () => {
    let listed = 0;
    let strokes = 0;
    let left = 0;
    for (let seed = 1; seed <= 200; seed++) {
      const dt = randomWeek(seed);
      for (const today of [MON, TUE, SAT, SUN, '2026-10-26']) {
        const week = reviewWeek(today);
        const got = weekSummary(dt, week, today).identities;
        expect(got, `seed ${seed} on ${today}`).toStrictEqual(oldWeekIdentities(dt, week, today));
        listed += got.length;
        strokes += got.reduce((n, x) => n + x.added, 0);
        left += Object.keys(dt.identities).length - got.length;
      }
    }
    expect(listed).toBeGreaterThan(1000);
    expect(strokes).toBeGreaterThan(5000);
    expect(left).toBeGreaterThan(500);
  });

  it('sums 500 identities over 30,000 check-ins of an accepted import in one pass, not two per identity', () => {
    const identities = Array.from({ length: 500 }, (_, i) => makeIdentity({ id: `i${i}`, order: i }));
    const habits = Array.from({ length: 1000 }, (_, i) => daily(`h${i}`, '2026-09-01', { identityId: `i${i >> 1}` }));
    // 30 done days each, from 19/09 to the week's Sunday.
    const checkIns = habits.flatMap((h) => doneRange(h.id, '2026-09-19', '2026-10-18'));
    const parsed = parseBackup(JSON.stringify(makeBackup(done({ identities, habits, checkIns }), NOW_ISO, 'test')));
    if (!parsed.ok) throw new Error('the import limits refuse the document');
    expect(Object.keys(parsed.data.checkIns)).toHaveLength(30_000);
    const started = performance.now();
    const s = weekSummary(parsed.data, LAST_WEEK, MON);
    // About 0.2 s alone, where two scans of every check-in per identity took about 15 s. The bound
    // leaves room for the whole suite running in parallel.
    expect(performance.now() - started).toBeLessThan(2000);
    expect(s.identities).toHaveLength(500);
    expect(s.identities[0]).toMatchObject({ identity: { id: 'i0' }, total: 60, added: 14 });
  }, 30_000);
});

describe('reflectHistory', () => {
  const run = (id: string, on: DateKey, kind: ScorecardRun['kind'] = 'rerun'): ScorecardRun => ({
    id,
    kind,
    on,
    at: `${on}T13:00:00.000Z`,
    entries: [{ id: 'e1', label: 'Pha cà phê', rating: '+' }],
  });

  it('lists noted weeks by their Sunday and runs with a predecessor by on, newest first, the run first on a tie', () => {
    const data = done(
      {},
      {
        weeklyReviews: {
          '2026-09-28': review('2026-09-28', { helped: 'Để sách sẵn' }),
          '2026-10-05': review('2026-10-05', { next: 'Giãn cơ' }),
          '2026-10-12': review('2026-10-12'),
        },
        scorecardRuns: { base: run('base', '2026-09-20', 'baseline'), r2: run('r2', '2026-10-11'), r3: run('r3', '2026-10-20') },
      },
    );
    expect(reflectHistory(data).map((x) => (x.kind === 'week' ? `week ${x.review.week}` : `run ${x.run.id}`))).toEqual([
      'run r3',
      'run r2',
      'week 2026-10-05',
      'week 2026-09-28',
    ]);
  });

  it('is empty with only a baseline and unnoted weeks', () => {
    const data = done({}, { weeklyReviews: { '2026-10-12': review('2026-10-12') }, scorecardRuns: { base: run('base', '2026-09-20', 'baseline') } });
    expect(reflectHistory(data)).toEqual([]);
  });
});

/** From a seeded LCG: five identities (tied orders, two archived, one never given a habit), up to 16
 *  habits under them and under a missing identity, some retired, some started after the week, some
 *  anchored to nothing, and done, skipped and missed check-ins from 20/09 to past the week, of an
 *  unknown habit too, logged at different hours and some days late. */
function randomWeek(seed: number): AppData {
  let s = seed >>> 0;
  const r = () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s / 2 ** 32;
  };
  const int = (lo: number, hi: number) => lo + Math.floor(r() * (hi - lo + 1));
  const pick = <T,>(xs: readonly T[]): T => xs[Math.floor(r() * xs.length)] as T;
  const archivedAt = '2026-10-01T00:00:00.000Z';
  const identities = [
    makeIdentity({ id: 'a', order: 1 }),
    makeIdentity({ id: 'b', order: 1, createdAt: '2026-01-01T00:00:00.000Z' }),
    makeIdentity({ id: 'c', order: 0, archivedAt }),
    makeIdentity({ id: 'd', order: 2 }),
    makeIdentity({ id: 'e', order: 3, archivedAt }),
  ];
  const habitIds = Array.from({ length: int(0, 16) }, (_, i) => `h${i}`);
  const habits = habitIds.map((id) =>
    daily(id, addDays('2026-09-20', int(0, 40)), {
      identityId: pick(['a', 'a', 'b', 'c', 'd', 'gone']),
      anchor: { type: 'entry', id: pick(['e1', 'e1', 'nope']) },
      stackOrder: int(0, 2),
      lifecycle: pick(['active', 'active', 'paused', 'retired'] as const),
    }),
  );
  const checkIns = [...habitIds, 'ghost'].flatMap((id) =>
    Array.from({ length: 40 }, (_, k) => addDays('2026-09-20', k)).flatMap((date): CheckIn[] => {
      if (r() < 0.4) return [];
      const roll = r();
      const c = roll < 0.75 ? checkIn(id, date, 'done') : roll < 0.9 ? checkIn(id, date, 'skipped') : checkIn(id, date, 'missed');
      return [{ ...c, loggedAt: `${addDays(date, pick([0, 0, 1, 3]))}T${pick(['01', '01', '13', '23'])}:00:00.000Z` }];
    }),
  );
  return done({ entries: [wake(), makeEntry({ id: 'e1', order: 2000, timeMin: hm(7) }), sleep()], identities, habits, checkIns });
}

// ---------- the per-identity scans weekSummary's identities replaced ----------
// Kept here only, as the reference the new version must match.

function oldWeekIdentities(dt: AppData, week: DateKey, today: DateKey): WeekSummary['identities'] {
  const cmp = (a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0);
  const { from, to } = weekRange(week, today);
  const statsOf = habitStatsFor(dt, today);
  const rows = habitsInDayOrder(dt)
    .filter((h) => h.startDate <= to)
    .map((habit) => {
      const stats = statsOf(habit);
      const w = weekHabit(habit, dt.checkIns, week, today, dt.settings.backfillDays);
      return { habit, week: w, rhythm: stats.rhythm.state, advice: stats.advice };
    });
  const ordered = Object.values(dt.identities).sort(
    (a, b) =>
      Number(a.archivedAt !== undefined) - Number(b.archivedAt !== undefined) ||
      a.order - b.order ||
      cmp(a.createdAt, b.createdAt) ||
      cmp(a.id, b.id),
  );
  const windowDays = diffDays(to, from) + 1;
  return ordered.flatMap((identity) => {
    const habits = rows.filter((r) => r.habit.identityId === identity.id);
    const strokes = voteStrokes(dt, { identityId: identity.id }, to, windowDays);
    if (habits.length === 0 && strokes.length === 0) return [];
    return [{ identity, total: votes(dt, identity.id), added: strokes.length, strokes, habits }];
  });
}
