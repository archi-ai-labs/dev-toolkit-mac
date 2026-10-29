import { describe, expect, it } from 'vitest';
import { shrinkHabit } from './commands';
import {
  calendarCells,
  canAnchor,
  dayStatus,
  getCheckIn,
  habitStats,
  isLastPending,
  pendingConfirmations,
  recent,
  recoveries,
  rhythm,
  todayState,
  totalReps,
  upgradeEligibility,
} from './rhythm';
import {
  TODAY,
  back,
  checkIn,
  doneRange,
  entryRef,
  habitRef,
  makeCtx,
  makeData,
  makeEntry,
  makeHabit,
  sleep,
  wake,
  type HabitInit,
} from './testFactories';
import type { CheckIn, CheckIns, Feel, Habit } from './types';

const BF = 7;
const ins = (...list: CheckIn[]): CheckIns =>
  Object.fromEntries(list.map((c) => [`${c.habitId}|${c.date}`, c])) as CheckIns;
const H = (over: Partial<HabitInit> = {}) => makeHabit({ id: 'h', startDate: back(60), ...over });
/** Done on every day of the last 60 except the listed offsets. */
const historyExcept = (...offsets: number[]) =>
  doneRange('h', back(60), back(1), offsets.map((n) => back(n)));

describe('dayStatus', () => {
  const h = H();
  it('never counts today or later', () => {
    expect(dayStatus(h, {}, TODAY, TODAY, BF)).toBe('notCounted');
    expect(dayStatus(h, {}, back(-1), TODAY, BF)).toBe('notCounted');
  });
  it('maps check-ins and the backfill window edges', () => {
    const c = ins(checkIn('h', back(1), 'done'), checkIn('h', back(2), 'skipped'), checkIn('h', back(3), 'missed'));
    expect(dayStatus(h, c, back(1), TODAY, BF)).toBe('done');
    expect(dayStatus(h, c, back(2), TODAY, BF)).toBe('skipped');
    expect(dayStatus(h, c, back(3), TODAY, BF)).toBe('missed');
    expect(dayStatus(h, c, back(7), TODAY, BF)).toBe('unconfirmed');
    expect(dayStatus(h, c, back(8), TODAY, BF)).toBe('implicitMiss');
  });
  it('is notCounted before start, while paused, off schedule and once retired', () => {
    expect(dayStatus(H({ startDate: back(3) }), {}, back(4), TODAY, BF)).toBe('notCounted');
    expect(dayStatus(H({ pauses: [{ from: back(5), to: back(2) }] }), {}, back(3), TODAY, BF)).toBe('notCounted');
    expect(dayStatus(H({ pauses: [{ from: back(5), to: back(2) }] }), {}, back(2), TODAY, BF)).toBe('unconfirmed');
    // 2026-10-18 is a Sunday.
    expect(dayStatus(H({ schedule: { kind: 'weekdays' } }), {}, '2026-10-18', TODAY, BF)).toBe('notCounted');
    expect(dayStatus(H({ lifecycle: 'retired' }), {}, back(1), TODAY, BF)).toBe('notCounted');
  });
});

describe('todayState', () => {
  it('covers every state', () => {
    expect(todayState(H(), {}, TODAY)).toBe('pending');
    expect(todayState(H(), ins(checkIn('h', TODAY, 'done')), TODAY)).toBe('done');
    expect(todayState(H(), ins(checkIn('h', TODAY, 'skipped', 'sick')), TODAY)).toBe('skipped');
    expect(todayState(H({ startDate: back(-1) }), {}, TODAY)).toBe('beforeStart');
    expect(todayState(H({ lifecycle: 'paused', pauses: [{ from: back(2) }] }), {}, TODAY)).toBe('paused');
    // Saturday 2026-10-24 for a weekday habit.
    expect(todayState(H({ schedule: { kind: 'weekdays' } }), {}, '2026-10-24')).toBe('notScheduled');
  });
  it('shows a bonus rep on an unscheduled day as done', () => {
    const c = ins(checkIn('h', '2026-10-24', 'done'));
    expect(todayState(H({ schedule: { kind: 'weekdays' } }), c, '2026-10-24')).toBe('done');
  });
  it('keeps a confirmed miss for today pending: today is never a miss', () => {
    expect(todayState(H(), ins(checkIn('h', TODAY, 'missed')), TODAY)).toBe('pending');
  });
  it('knows the last habit still pending today', () => {
    const a = makeHabit({ id: 'a', startDate: back(30) });
    const b = makeHabit({ id: 'b', startDate: back(30) });
    const paused = makeHabit({ id: 'p', startDate: back(30), lifecycle: 'paused', pauses: [{ from: back(2) }] });
    const both = makeData({ habits: [a, b, paused] });
    expect(isLastPending(both, 'a', TODAY)).toBe(false);
    const bDone = makeData({ habits: [a, b, paused], checkIns: [checkIn('b', TODAY, 'skipped', 'sick')] });
    expect(isLastPending(bDone, 'a', TODAY)).toBe(true);
    // A habit that is not pending itself (done, or a bonus rep on an off day) closes nothing.
    expect(isLastPending(bDone, 'b', TODAY)).toBe(false);
    expect(isLastPending(makeData({ habits: [a] }), 'a', TODAY)).toBe(true);
  });
  it('shows a bonus rep before the start date as done, without touching the rhythm numbers', () => {
    // Flow B after the cue has passed: the habit starts tomorrow, the user taps the dotted check today.
    const h = H({ startDate: back(-1) });
    const c = ins(checkIn('h', TODAY, 'done'));
    expect(todayState(h, c, TODAY)).toBe('done');
    expect(todayState(h, ins(checkIn('h', TODAY, 'skipped')), TODAY)).toBe('skipped');
    expect(todayState(h, ins(checkIn('h', TODAY, 'missed')), TODAY)).toBe('beforeStart');
    const stats = habitStats(makeData({ habits: [h], checkIns: Object.values(c) }), h, TODAY);
    expect(stats).toMatchObject({
      today: 'done',
      totalReps: 1,
      recent: { done: 0, scheduled: 0 },
      recoveries: 0,
      canAnchor: { done: 0, considered: 0 },
    });
  });
  it('a pause still wins over a check-in', () => {
    const h = H({ lifecycle: 'paused', pauses: [{ from: back(2) }] });
    expect(todayState(h, ins(checkIn('h', TODAY, 'done')), TODAY)).toBe('paused');
  });
});

describe('rhythm', () => {
  it('is onTrack after a done yesterday', () => {
    expect(rhythm(H(), ins(...historyExcept()), TODAY, BF)).toEqual({ state: 'onTrack', pending: [] });
  });

  it('is onTrack when there is no counted day yet', () => {
    expect(rhythm(H({ startDate: TODAY }), {}, TODAY, BF)).toEqual({ state: 'onTrack', pending: [] });
  });

  it('done today repairs any earlier misses', () => {
    const c = ins(...historyExcept(1, 2), checkIn('h', back(1), 'missed'), checkIn('h', back(2), 'missed'));
    expect(rhythm(H(), c, TODAY, BF).state).toBe('missedTwice');
    const fixed = { ...c, ...ins(checkIn('h', TODAY, 'done')) };
    expect(rhythm(H(), fixed, TODAY, BF)).toEqual({ state: 'onTrack', pending: [] });
  });

  it('yesterday unlogged gives unconfirmed with pending = [yesterday]', () => {
    expect(rhythm(H(), ins(...historyExcept(1)), TODAY, BF)).toEqual({ state: 'unconfirmed', pending: [back(1)] });
  });

  it('one confirmed miss gives missedOnce with lastMiss', () => {
    const c = ins(...historyExcept(1), checkIn('h', back(1), 'missed'));
    expect(rhythm(H(), c, TODAY, BF)).toEqual({ state: 'missedOnce', pending: [], lastMiss: back(1) });
  });

  it('a miss behind a later done no longer counts', () => {
    const c = ins(...historyExcept(3), checkIn('h', back(3), 'missed'));
    expect(rhythm(H(), c, TODAY, BF)).toEqual({ state: 'onTrack', pending: [] });
    // Unlogged days in front of the miss are collected first.
    const c2 = ins(...historyExcept(1, 2, 3), checkIn('h', back(3), 'missed'));
    expect(rhythm(H(), c2, TODAY, BF)).toEqual({ state: 'unconfirmed', pending: [back(1), back(2)] });
  });

  it('two confirmed misses give missedTwice', () => {
    const c = ins(...historyExcept(1, 2), checkIn('h', back(1), 'missed'), checkIn('h', back(2), 'missed'));
    expect(rhythm(H(), c, TODAY, BF)).toEqual({ state: 'missedTwice', pending: [], lastMiss: back(1) });
  });

  it('one confirmed plus one unconfirmed gives unconfirmed, pending only the unlogged day', () => {
    const c = ins(...historyExcept(1, 2), checkIn('h', back(1), 'missed'));
    expect(rhythm(H(), c, TODAY, BF)).toEqual({ state: 'unconfirmed', pending: [back(2)], lastMiss: back(1) });
    const c2 = ins(...historyExcept(1, 2), checkIn('h', back(2), 'missed'));
    expect(rhythm(H(), c2, TODAY, BF)).toEqual({ state: 'unconfirmed', pending: [back(1)], lastMiss: back(2) });
  });

  it('two unlogged days give unconfirmed with both dates, newest first', () => {
    expect(rhythm(H(), ins(...historyExcept(1, 2)), TODAY, BF)).toEqual({
      state: 'unconfirmed',
      pending: [back(1), back(2)],
    });
  });

  it('unlogged days older than the backfill window are implicit misses (missedTwice)', () => {
    // The whole window is paused, so the last counted days are 8 and 9 days ago.
    const h = H({ pauses: [{ from: back(7), to: TODAY }] });
    const c = ins(...historyExcept(8, 9));
    expect(rhythm(h, c, TODAY, BF)).toEqual({ state: 'missedTwice', pending: [], lastMiss: back(8) });
    // A brand-new habit that was never logged for 10 days, with a short window.
    const h2 = H({ startDate: back(10) });
    expect(rhythm(h2, {}, TODAY, 1)).toEqual({ state: 'unconfirmed', pending: [back(1)], lastMiss: back(2) });
    expect(rhythm(h2, ins(checkIn('h', back(1), 'skipped')), TODAY, 1)).toEqual({
      state: 'missedTwice',
      pending: [],
      lastMiss: back(2),
    });
  });

  it('skipped days are transparent', () => {
    const c = ins(
      ...historyExcept(1, 2, 3),
      checkIn('h', back(1), 'skipped', 'sick'),
      checkIn('h', back(2), 'missed'),
      checkIn('h', back(3), 'skipped', 'travel'),
    );
    expect(rhythm(H(), c, TODAY, BF)).toEqual({ state: 'missedOnce', pending: [], lastMiss: back(2) });
  });

  it('a pause is transparent', () => {
    const h = H({ pauses: [{ from: back(5), to: back(1) }] });
    // back(5)..back(2) paused; back(1) missed; back(6) done.
    const c = ins(...historyExcept(1, 2, 3, 4, 5), checkIn('h', back(1), 'missed'));
    expect(rhythm(h, c, TODAY, BF)).toEqual({ state: 'missedOnce', pending: [], lastMiss: back(1) });
  });

  it('is onTrack before the start date and does not walk before it', () => {
    expect(rhythm(H({ startDate: back(-3) }), {}, TODAY, BF).state).toBe('onTrack');
    // Started yesterday and missed it: one miss only, nothing before start.
    const h = H({ startDate: back(1) });
    expect(rhythm(h, ins(checkIn('h', back(1), 'missed')), TODAY, BF).state).toBe('missedOnce');
  });

  it('a weekday habit on Monday with Thursday and Friday missed is missedTwice (weekend ignored)', () => {
    const monday = '2026-10-26';
    const h = H({ schedule: { kind: 'weekdays' } });
    const c = ins(
      ...doneRange('h', back(60), '2026-10-21'),
      checkIn('h', '2026-10-22', 'missed'),
      checkIn('h', '2026-10-23', 'missed'),
    );
    expect(rhythm(h, c, monday, BF)).toEqual({ state: 'missedTwice', pending: [], lastMiss: '2026-10-23' });
  });

  it('judges each day against the schedule in force that day', () => {
    // Daily until 4 days ago, then weekends only. Today is Thursday 2026-10-22.
    const h = H({
      schedules: [
        { from: back(60), value: { kind: 'daily' } },
        { from: back(4), value: { kind: 'weekends' } },
      ],
    });
    // Mon–Wed (back 3..1) are off the new schedule; Sun back(4) is on it; Sat back(5) was daily then.
    const c = ins(...doneRange('h', back(60), back(5)), checkIn('h', back(4), 'missed'));
    expect(rhythm(h, c, TODAY, BF)).toEqual({ state: 'missedOnce', pending: [], lastMiss: back(4) });
    // Old days are still judged as daily: an unlogged Saturday back(5) counts.
    const c2 = ins(...doneRange('h', back(60), back(7)), checkIn('h', back(4), 'missed'));
    expect(rhythm(h, c2, TODAY, BF)).toEqual({ state: 'unconfirmed', pending: [back(5)], lastMiss: back(4) });
  });

  it('stops within the hard cap on very old habits', () => {
    const h = H({ startDate: '1990-01-01' });
    const c = ins(checkIn('h', back(1), 'skipped'));
    expect(rhythm(h, c, TODAY, BF)).toEqual({ state: 'unconfirmed', pending: [back(2), back(3)] });
    expect(recoveries(h, c, TODAY, BF)).toBe(0);
  });
});

describe('recent, totalReps and recoveries', () => {
  it('counts the last n considered days, with today only when done', () => {
    const c = ins(...historyExcept(2, 3), checkIn('h', back(3), 'missed'));
    // back(2) is unconfirmed: excluded from both numbers.
    expect(recent(H(), c, TODAY, BF, 5)).toEqual({ done: 4, scheduled: 5 });
    const withToday = { ...c, ...ins(checkIn('h', TODAY, 'done')) };
    expect(recent(H(), withToday, TODAY, BF, 5)).toEqual({ done: 4, scheduled: 5 });
    expect(recent(H(), withToday, TODAY, BF, 30)).toEqual({ done: 29, scheduled: 30 });
  });

  it('excludes skipped and unscheduled days', () => {
    const h = H({ schedule: { kind: 'custom', days: [1] } }); // Mondays only
    const c = ins(...doneRange('h', back(60), back(1)), checkIn('h', '2026-10-19', 'skipped'));
    // 9 Mondays since the start (2026-08-23), one skipped. Reps on other days are bonus reps.
    expect(recent(h, c, TODAY, BF)).toEqual({ done: 8, scheduled: 8 });
  });

  it('a 1-day-per-week habit reaches 30 considered days', () => {
    const h = H({ startDate: back(400), schedule: { kind: 'custom', days: [4] } });
    const c = ins(...doneRange('h', back(400), back(1)));
    expect(recent(h, c, TODAY, BF)).toEqual({ done: 30, scheduled: 30 });
  });

  it('a bonus rep on an unscheduled day counts in totalReps but not in recent', () => {
    const h = H({ startDate: '2026-10-19', schedule: { kind: 'weekdays' } });
    const saturday = '2026-10-24';
    const c = ins(...doneRange('h', '2026-10-19', '2026-10-23'), checkIn('h', saturday, 'done'));
    const before = recent(h, c, saturday, BF);
    expect(totalReps('h', c)).toBe(6);
    expect(before).toEqual({ done: 5, scheduled: 5 });
    const without = ins(...doneRange('h', '2026-10-19', '2026-10-23'));
    expect(recent(h, without, saturday, BF)).toEqual(before);
    expect(totalReps('h', without)).toBe(5);
  });

  it('totalReps counts only done check-ins of that habit, any day', () => {
    const c = ins(
      checkIn('h', back(1), 'done', 'more'),
      checkIn('h', back(2), 'missed'),
      checkIn('h', back(3), 'skipped'),
      checkIn('other', back(1), 'done'),
      checkIn('h', back(200), 'done'),
    );
    expect(totalReps('h', c)).toBe(2);
  });

  it('recoveries counts each done right after a miss and ignores unconfirmed days', () => {
    const h = H({ startDate: back(20) });
    const c = ins(
      ...doneRange('h', back(20), back(1), [back(15), back(10), back(9), back(3), back(2)]),
      checkIn('h', back(15), 'missed'), // done at 14: recovery 1
      checkIn('h', back(10), 'missed'),
      checkIn('h', back(9), 'missed'), // done at 8: recovery 2
      checkIn('h', back(3), 'missed'), // back(2) unconfirmed, done at 1: recovery 3
    );
    expect(recoveries(h, c, TODAY, BF)).toBe(3);
    // Unconfirmed alone is not a miss.
    const c2 = ins(...doneRange('h', back(20), back(1), [back(2)]));
    expect(recoveries(h, c2, TODAY, BF)).toBe(0);
  });

  it('recoveries counts implicit misses and a done today', () => {
    const h = H({ startDate: back(20) });
    const c = ins(...doneRange('h', back(20), back(12), [back(15)]), checkIn('h', TODAY, 'done'));
    // back(15) implicit miss -> back(14) done: 1. back(11)..back(8) implicit, back(7)..back(1) unconfirmed,
    // today done follows the implicit miss at back(8): 2.
    expect(recoveries(h, c, TODAY, BF)).toBe(2);
  });
});

describe('canAnchor', () => {
  const threshold = { window: 14, minDone: 10 };
  it('needs 10 done of the last 14 considered days', () => {
    const misses = [1, 2, 3, 4];
    const c = ins(...historyExcept(...misses), ...misses.map((n) => checkIn('h', back(n), 'missed')));
    expect(canAnchor(H(), c, TODAY, threshold, BF)).toEqual({ ok: true, done: 10, needed: 10, window: 14, considered: 14 });
    const five = [1, 2, 3, 4, 5];
    const c2 = ins(...historyExcept(...five), ...five.map((n) => checkIn('h', back(n), 'missed')));
    expect(canAnchor(H(), c2, TODAY, threshold, BF)).toEqual({ ok: false, done: 9, needed: 10, window: 14, considered: 14 });
  });
  it('ignores unconfirmed days instead of counting them as misses', () => {
    const c = ins(...historyExcept(1, 2, 3, 4, 5));
    expect(canAnchor(H(), c, TODAY, threshold, BF).done).toBe(14);
  });
  it('requires an active habit', () => {
    const c = ins(...historyExcept());
    expect(canAnchor(H({ lifecycle: 'paused' }), c, TODAY, threshold, BF).ok).toBe(false);
  });
  it('fails for a young habit with too few reps', () => {
    const h = H({ startDate: back(5) });
    expect(canAnchor(h, ins(...doneRange('h', back(5), back(1))), TODAY, threshold, BF)).toEqual({
      ok: false,
      done: 5,
      needed: 10,
      window: 14,
      considered: 5,
    });
  });
});

describe('upgradeEligibility', () => {
  const threshold = { window: 14, minDone: 12, minDaysOnLevel: 21 };
  const twoMisses = (h: Habit) =>
    ins(...doneRange('h', h.startDate, back(1), [back(3), back(6)]), checkIn('h', back(3), 'missed'), checkIn('h', back(6), 'missed'));

  it('is false at 12/14 with 20 days on the level', () => {
    const h = H({ startDate: back(20) });
    expect(upgradeEligibility(h, twoMisses(h), TODAY, threshold, BF)).toEqual({
      eligible: false,
      done: 12,
      window: 14,
      daysOnLevel: 20,
      considered: 14,
    });
  });

  it('is true at 12/14 with 21 days on the level', () => {
    const h = H({ startDate: back(21) });
    expect(upgradeEligibility(h, twoMisses(h), TODAY, threshold, BF)).toEqual({
      eligible: true,
      done: 12,
      window: 14,
      daysOnLevel: 21,
      considered: 14,
    });
  });

  it('is false below 12 done', () => {
    const h = H({ startDate: back(30) });
    const c = ins(
      ...doneRange('h', h.startDate, back(1), [back(2), back(4), back(6)]),
      ...[2, 4, 6].map((n) => checkIn('h', back(n), 'missed')),
    );
    expect(upgradeEligibility(h, c, TODAY, threshold, BF).eligible).toBe(false);
  });

  it('is reset by shrinkHabit and only counts days at the current level', () => {
    const h = H({ startDate: back(40) });
    const data = makeData({ habits: [h], checkIns: Object.values(twoMisses(h)) });
    expect(upgradeEligibility(h, data.checkIns, TODAY, threshold, BF).eligible).toBe(true);
    const shrunk = shrinkHabit(data, { id: 'h', text: 'Chỉ mở sách' }, makeCtx());
    const h2 = shrunk.habits.h as Habit;
    expect(upgradeEligibility(h2, shrunk.checkIns, TODAY, threshold, BF)).toEqual({
      eligible: false,
      done: 0,
      window: 14,
      daysOnLevel: 0,
      considered: 0,
    });
    // 21 days later, with every day done at the new level, it is eligible again.
    const later = back(-21);
    const c = { ...shrunk.checkIns, ...ins(...doneRange('h', TODAY, back(1, later))) };
    expect(upgradeEligibility(h2, c, later, threshold, BF)).toEqual({
      eligible: true,
      done: 14,
      window: 14,
      daysOnLevel: 21,
      considered: 14,
    });
  });

  it('requires a full window of considered days', () => {
    const h = H({ startDate: back(30), schedule: { kind: 'custom', days: [1] } });
    const c = ins(...doneRange('h', back(30), back(1)));
    expect(upgradeEligibility(h, c, TODAY, threshold, BF).eligible).toBe(false);
  });

  it('reports how many considered days the window found: skipped and unconfirmed days are not counted', () => {
    // Mondays from 21/9 to 19/10: five of them.
    const monday = H({ startDate: back(31), schedule: { kind: 'custom', days: [1] } });
    expect(upgradeEligibility(monday, ins(...doneRange('h', back(31), back(1))), TODAY, threshold, BF).considered).toBe(5);
    const h = H({ startDate: back(10) });
    const c = ins(...doneRange('h', back(10), back(4)), checkIn('h', back(3), 'skipped'), checkIn('h', back(2), 'missed'));
    expect(upgradeEligibility(h, c, TODAY, threshold, BF)).toMatchObject({ considered: 8, done: 7 });
  });
});

describe('calendarCells', () => {
  it('is a Monday-first grid ending with the week containing today', () => {
    const cells = calendarCells(H(), {}, TODAY, BF);
    expect(cells).toHaveLength(35);
    expect(cells[0]?.date).toBe('2026-09-21'); // Monday
    expect(cells[34]?.date).toBe('2026-10-25'); // Sunday
    expect(cells.filter((c) => c.isToday).map((c) => c.date)).toEqual([TODAY]);
  });

  it('marks statuses, sizes, reasons, loggable and future days', () => {
    const h = H({ schedule: { kind: 'weekdays' } });
    const c = ins(
      checkIn('h', back(1), 'done', 'more'),
      checkIn('h', back(2), 'skipped', 'sick'),
      checkIn('h', back(3), 'missed'),
      checkIn('h', '2026-10-18', 'done'), // Sunday bonus
      checkIn('h', TODAY, 'done'),
    );
    const byDate = new Map(calendarCells(h, c, TODAY, BF).map((x) => [x.date, x]));
    expect(byDate.get(back(1))).toMatchObject({ status: 'done', size: 'more', loggable: true });
    expect(byDate.get(back(2))).toMatchObject({ status: 'skipped', skipReason: 'sick' });
    expect(byDate.get(back(3))?.status).toBe('missed');
    expect(byDate.get('2026-10-18')).toMatchObject({ status: 'done', size: 'twoMinute' });
    expect(byDate.get('2026-10-17')?.status).toBe('notCounted'); // Saturday
    expect(byDate.get('2026-10-16')?.status).toBe('unconfirmed'); // Friday, 6 days ago, unlogged
    expect(byDate.get('2026-10-13')).toMatchObject({ status: 'implicitMiss', loggable: false });
    expect(byDate.get(back(7))?.loggable).toBe(true);
    expect(byDate.get(back(8))?.loggable).toBe(false);
    expect(byDate.get(TODAY)).toMatchObject({ status: 'done', isToday: true, loggable: true, isFuture: false });
    expect(byDate.get('2026-10-23')).toMatchObject({ status: 'notCounted', isFuture: true, loggable: false });
  });
});

describe('pendingConfirmations', () => {
  it('lists unconfirmed days of active habits, newest first, then in day order', () => {
    const entries = [
      wake(),
      makeEntry({ id: 'e1', order: 2000, timeMin: 420 }),
      makeEntry({ id: 'e2', order: 3000, timeMin: 600 }),
      sleep(),
    ];
    const late = makeHabit({ id: 'late', anchor: entryRef('e2'), startDate: back(30) });
    const early = makeHabit({ id: 'early', anchor: entryRef('e1'), startDate: back(30) });
    const chained = makeHabit({ id: 'chained', anchor: habitRef('early'), startDate: back(30) });
    const paused = makeHabit({ id: 'paused', lifecycle: 'paused', pauses: [{ from: back(3) }], startDate: back(30) });
    const retired = makeHabit({ id: 'retired', lifecycle: 'retired', startDate: back(30) });
    const habits = [late, early, chained, paused, retired];
    const checkIns = habits.flatMap((h) => doneRange(h.id, back(30), back(1), [back(1), back(3)]));
    const data = makeData({ entries, habits, checkIns: [...checkIns, checkIn('late', back(3), 'missed')] });
    expect(pendingConfirmations(data, TODAY)).toEqual([
      { habitId: 'early', date: back(1) },
      { habitId: 'chained', date: back(1) },
      { habitId: 'late', date: back(1) },
      { habitId: 'early', date: back(3) },
      { habitId: 'chained', date: back(3) },
    ]);
  });

  it('respects settings.backfillDays', () => {
    const h = makeHabit({ id: 'h', startDate: back(30) });
    const data = makeData({ habits: [h], settings: { backfillDays: 2 } });
    expect(pendingConfirmations(data, TODAY)).toEqual([
      { habitId: 'h', date: back(1) },
      { habitId: 'h', date: back(2) },
    ]);
  });

  it('orders a 20,000-deep chain without recursion, in chain order', () => {
    const depth = 20_000;
    const chain = Array.from({ length: depth }, (_, i) =>
      makeHabit({ id: `c${i}`, anchor: i === 0 ? entryRef('e1') : habitRef(`c${i - 1}`), startDate: back(30) }),
    );
    // Listed newest first, so only the day order can put c0 first.
    const data = makeData({ habits: [...chain].reverse(), settings: { backfillDays: 1 } });
    const started = performance.now();
    const pending = pendingConfirmations(data, TODAY);
    expect(performance.now() - started).toBeLessThan(2000);
    expect(pending.map((p) => p.habitId)).toEqual(chain.map((h) => h.id));
  });
});

describe('habitStats', () => {
  it('composes every derived number from settings', () => {
    const h = makeHabit({ id: 'h', startDate: back(30) });
    const checkIns = [...doneRange('h', back(30), back(2)), checkIn('h', back(1), 'missed')];
    const data = makeData({ habits: [h], checkIns });
    const s = habitStats(data, h, TODAY);
    expect(s).toEqual({
      today: 'pending',
      rhythm: { state: 'missedOnce', pending: [], lastMiss: back(1) },
      totalReps: 29,
      recent: { done: 29, scheduled: 30 },
      recoveries: 0,
      canAnchor: { ok: true, done: 13, needed: 10, window: 14, considered: 14 },
      upgrade: { eligible: true, done: 13, window: 14, daysOnLevel: 30, considered: 14 },
      feel: { recent: [] },
      advice: { kind: 'upgrade', reason: 'steady', done: 13, window: 14 },
    });
    expect(getCheckIn(data.checkIns, 'h', back(1))?.status).toBe('missed');
  });

  it('wires the recent feels, their signal and the level advice (SPEC §14.6)', () => {
    const h = makeHabit({ id: 'h', startDate: back(30) });
    const felt = (d: number, feel: Feel): CheckIn => ({ ...checkIn('h', back(d), 'done'), feel }) as CheckIn;
    const done = doneRange('h', back(30), back(1), [back(2), back(5), back(9)]);
    const light = makeData({ habits: [h], checkIns: [...done, felt(2, 'light'), felt(5, 'light'), felt(9, 'right')] });
    expect(habitStats(light, h, TODAY)).toMatchObject({
      feel: { recent: ['light', 'light', 'right'], signal: 'light' },
      advice: { kind: 'upgrade', reason: 'light', done: 14, window: 14 },
    });
    const heavy = makeData({ habits: [h], checkIns: [...done, felt(2, 'heavy'), felt(5, 'light'), felt(9, 'light')] });
    expect(habitStats(heavy, h, TODAY)).toMatchObject({ feel: { signal: 'heavy' }, advice: { kind: 'shrink' } });
    const right = makeData({ habits: [h], checkIns: [...done, felt(2, 'right'), felt(5, 'light'), felt(9, 'light')] });
    expect(habitStats(right, h, TODAY).feel).toEqual({ recent: ['right', 'light', 'light'] });
  });

  it('gives no advice while the habit is missed twice, even when an upgrade is eligible', () => {
    const h = makeHabit({ id: 'h', startDate: back(60) });
    const checkIns = [...doneRange('h', back(60), back(3)), checkIn('h', back(2), 'missed'), checkIn('h', back(1), 'missed')];
    const s = habitStats(makeData({ habits: [h], checkIns }), h, TODAY);
    expect(s.rhythm.state).toBe('missedTwice');
    expect(s.upgrade.eligible).toBe(true);
    expect(s.advice).toBeNull();
  });
});
