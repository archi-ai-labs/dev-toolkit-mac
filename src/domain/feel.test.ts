import { describe, expect, it } from 'vitest';
import { levelUpHabit, logDay, shrinkHabit } from './commands';
import {
  FEEL_ASK_EVERY_DAYS,
  FEEL_ASK_MIN_DAYS,
  FEEL_WINDOW_DAYS,
  FEELS,
  feelAskDue,
  feelOn,
  feelSignal,
  levelAdvice,
  recentFeels,
} from './feel';
import { habitStats } from './rhythm';
import { TODAY, back, checkIn, doneRange, habitIn, makeCtx, makeData, makeHabit, type HabitInit } from './testFactories';
import type { AppData, CheckIn, DateKey, Feel, Habit, HabitStats } from './types';

// Thursday 22/10/2026 (testFactories.TODAY). Days are counted back from it.

const felt = (habitId: string, date: DateKey, feel?: Feel, asked?: true): CheckIn => ({
  ...(checkIn(habitId, date, 'done') as Extract<CheckIn, { status: 'done' }>),
  ...(feel ? { feel } : {}),
  ...(asked ? { feelAsked: asked } : {}),
});

const TH = { window: 14, minDone: 12, minDaysOnLevel: 21 };

describe('constants', () => {
  it('match SPEC §14.6', () => {
    expect([FEEL_ASK_EVERY_DAYS, FEEL_ASK_MIN_DAYS, FEEL_WINDOW_DAYS]).toEqual([7, 7, 28]);
    expect(FEELS).toEqual(['light', 'right', 'heavy']);
  });
});

describe('feelOn', () => {
  it("reads a done check-in's feel and nothing else", () => {
    const data = makeData({
      checkIns: [felt('h', back(1), 'heavy'), felt('h', back(2)), { ...checkIn('h', back(3), 'missed'), feel: 'light' } as CheckIn],
    });
    expect(feelOn(data.checkIns, 'h', back(1))).toBe('heavy');
    expect(feelOn(data.checkIns, 'h', back(2))).toBeUndefined();
    expect(feelOn(data.checkIns, 'h', back(3))).toBeUndefined();
    expect(feelOn(data.checkIns, 'h', back(4))).toBeUndefined();
  });
});

describe('recentFeels', () => {
  const h = makeHabit({ id: 'h', startDate: back(60) });

  it('looks back over today − 27 … today: 27 days back is in, 28 is out', () => {
    const data = makeData({ habits: [h], checkIns: [felt('h', back(27), 'light'), felt('h', back(28), 'heavy')] });
    expect(recentFeels(h, data.checkIns, TODAY)).toEqual(['light']);
  });

  it('is newest first, at most n, today included', () => {
    const data = makeData({
      habits: [h],
      checkIns: [felt('h', TODAY, 'heavy'), felt('h', back(3), 'light'), felt('h', back(5)), felt('h', back(8), 'right'), felt('h', back(9), 'light')],
    });
    expect(recentFeels(h, data.checkIns, TODAY)).toEqual(['heavy', 'light', 'right']);
    expect(recentFeels(h, data.checkIns, TODAY, 2)).toEqual(['heavy', 'light']);
    expect(recentFeels(h, data.checkIns, TODAY, 5)).toEqual(['heavy', 'light', 'right', 'light']);
  });

  it('ignores other habits and check-ins that are not done', () => {
    const data = makeData({
      habits: [h],
      checkIns: [felt('other', back(1), 'heavy'), { ...checkIn('h', back(2), 'skipped'), feel: 'heavy' } as CheckIn],
    });
    expect(recentFeels(h, data.checkIns, TODAY)).toEqual([]);
  });

  it('starts again at a level change: feels about the old bar no longer count', () => {
    const data = makeData({ habits: [h], checkIns: [felt('h', back(1), 'heavy'), felt('h', back(4), 'heavy')] });
    const shrunk = shrinkHabit(data, { id: 'h', text: 'Chỉ mở sách' }, makeCtx({ today: back(1) }));
    const h2 = habitIn(shrunk, 'h');
    // The new level starts on 21/10, and shrinkHabit cleared that day's feel.
    expect(recentFeels(h2, shrunk.checkIns, TODAY)).toEqual([]);
    const later = { ...shrunk.checkIns, [`h|${TODAY}`]: felt('h', TODAY, 'right') };
    expect(recentFeels(h2, later, TODAY)).toEqual(['right']);
  });
});

describe('feelSignal', () => {
  it.each<[Feel[], 'light' | 'heavy' | undefined]>([
    [['heavy'], 'heavy'],
    [['heavy', 'light'], 'heavy'],
    [['right', 'heavy'], undefined],
    [['light', 'light'], 'light'],
    [['light', 'light', 'heavy'], 'light'],
    [['light'], undefined],
    [['light', 'right'], undefined],
    [['right', 'right'], undefined],
    [[], undefined],
  ])('%j -> %s', (recent, signal) => {
    expect(feelSignal(recent)).toBe(signal);
  });
});

describe('levelAdvice', () => {
  const h = makeHabit({ id: 'h' });
  const stats = (over: {
    state?: HabitStats['rhythm']['state'];
    eligible?: boolean;
    done?: number;
    considered?: number;
    signal?: 'light' | 'heavy';
  }): Pick<HabitStats, 'rhythm' | 'upgrade' | 'feel'> => ({
    rhythm: { state: over.state ?? 'onTrack', pending: [] },
    upgrade: { eligible: over.eligible ?? false, done: over.done ?? 14, window: 14, daysOnLevel: 30, considered: over.considered ?? 14 },
    feel: { recent: [], ...(over.signal ? { signal: over.signal } : {}) },
  });

  it('rule 1: nothing for a habit that is not active, or while it is missed twice', () => {
    expect(levelAdvice({ ...h, lifecycle: 'paused' }, stats({ eligible: true }), TH)).toBeNull();
    expect(levelAdvice({ ...h, lifecycle: 'retired' }, stats({ signal: 'heavy' }), TH)).toBeNull();
    expect(levelAdvice(h, stats({ state: 'missedTwice', eligible: true }), TH)).toBeNull();
    expect(levelAdvice(h, stats({ state: 'missedTwice', signal: 'heavy' }), TH)).toBeNull();
  });

  it('rule 2: heavy beats an eligible upgrade', () => {
    expect(levelAdvice(h, stats({ signal: 'heavy', eligible: true }), TH)).toEqual({ kind: 'shrink' });
    expect(levelAdvice(h, stats({ state: 'missedOnce', signal: 'heavy' }), TH)).toEqual({ kind: 'shrink' });
  });

  it("rule 3: an eligible upgrade, 'light' only when the signal is light", () => {
    expect(levelAdvice(h, stats({ eligible: true, done: 13 }), TH)).toEqual({ kind: 'upgrade', reason: 'steady', done: 13, window: 14 });
    expect(levelAdvice(h, stats({ eligible: true, signal: 'light' }), TH)).toEqual({
      kind: 'upgrade',
      reason: 'light',
      done: 14,
      window: 14,
    });
  });

  it('rule 4: light but missed over a full window points at the cue', () => {
    expect(levelAdvice(h, stats({ signal: 'light', considered: 14, done: 11 }), TH)).toEqual({ kind: 'cue' });
    expect(levelAdvice(h, stats({ signal: 'light', considered: 13, done: 9 }), TH)).toBeNull();
    expect(levelAdvice(h, stats({ signal: 'light', considered: 14, done: 12 }), TH)).toBeNull();
    expect(levelAdvice(h, stats({ considered: 14, done: 5 }), TH)).toBeNull();
  });

  it('rule 5: otherwise nothing', () => {
    expect(levelAdvice(h, stats({}), TH)).toBeNull();
  });

  describe('through habitStats (the v1 gate stands)', () => {
    /** Every day done from the start except back(3) and back(6), with feels on back(1) and back(2). */
    const lightData = (startDaysAgo: number, extraMisses: number[] = []): { data: AppData; h: Habit } => {
      const habit = makeHabit({ id: 'h', startDate: back(startDaysAgo) });
      const misses = [3, 6, ...extraMisses];
      const checkIns = [
        ...doneRange('h', back(startDaysAgo), back(3), misses.map((n) => back(n))),
        ...misses.map((n) => checkIn('h', back(n), 'missed')),
        felt('h', back(2), 'light'),
        felt('h', back(1), 'light'),
      ];
      return { data: makeData({ habits: [habit], checkIns }), h: habit };
    };

    it('light at 20 days on the level gives nothing: feel never shortens the gate', () => {
      const { data, h: habit } = lightData(20);
      expect(habitStats(data, habit, TODAY).advice).toBeNull();
    });

    it('light at 21 days with 12 of 14 is the upgrade, worded light', () => {
      const { data, h: habit } = lightData(21);
      expect(habitStats(data, habit, TODAY).advice).toEqual({ kind: 'upgrade', reason: 'light', done: 12, window: 14 });
    });

    it('light with 14 considered and 11 done is the cue', () => {
      const { data, h: habit } = lightData(30, [8]);
      expect(habitStats(data, habit, TODAY).upgrade).toMatchObject({ considered: 14, done: 11 });
      expect(habitStats(data, habit, TODAY).advice).toEqual({ kind: 'cue' });
    });

    it('light with 13 considered is nothing yet', () => {
      // Started 13 days ago: today is pending, so the 13 past days are all there is.
      const habit = makeHabit({ id: 'h', startDate: back(13) });
      const checkIns = [
        ...doneRange('h', back(13), back(3), [back(5), back(7)]),
        checkIn('h', back(5), 'missed'),
        checkIn('h', back(7), 'missed'),
        felt('h', back(2), 'light'),
        felt('h', back(1), 'light'),
      ];
      const data = makeData({ habits: [habit], checkIns });
      expect(habitStats(data, habit, TODAY).upgrade).toMatchObject({ considered: 13, done: 11 });
      expect(habitStats(data, habit, TODAY).advice).toBeNull();
    });

    it('a paused habit gets nothing', () => {
      const { data, h: habit } = lightData(30);
      const paused: Habit = { ...habit, lifecycle: 'paused', pauses: [{ from: TODAY }] };
      expect(habitStats({ ...data, habits: { h: paused } }, paused, TODAY).advice).toBeNull();
    });
  });
});

describe('feelAskDue', () => {
  const daily = (startDaysAgo: number, over: Partial<HabitInit> = {}) => makeHabit({ id: 'h', startDate: back(startDaysAgo), ...over });
  const due = (h: Habit, checkIns: CheckIn[] = [], today: DateKey = TODAY, extra: Habit[] = []) =>
    feelAskDue(makeData({ habits: [h, ...extra], checkIns }), h, today);

  it('never asks in the first 7 days of the first level', () => {
    expect(due(daily(3))).toBe(false);
    expect(due(daily(6))).toBe(false);
    expect(due(daily(7))).toBe(true);
  });

  it("counts the first 7 days by the habit's age, so a shrink in the first week does not shorten them", () => {
    const start = back(2);
    let data = makeData({ habits: [daily(2)], checkIns: [felt('h', start)] });
    data = shrinkHabit(data, { id: 'h', text: 'Chỉ mở sách' }, makeCtx({ today: back(1) }));
    expect(habitIn(data, 'h').levels.at(-1)).toMatchObject({ from: back(1), reason: 'shrink' });
    expect(feelAskDue(data, habitIn(data, 'h'), TODAY)).toBe(false);
    // Day 8 of a habit shrunk on its second day.
    const older = daily(7, {
      levels: [
        { from: back(7), text: 'Mở sách', reason: 'start' },
        { from: back(6), text: 'Chạm vào sách', reason: 'shrink' },
      ],
    });
    expect(due(older)).toBe(true);
  });

  it('asks at most once a week: not the day after a feel or a feelAsked, again 7 days later', () => {
    const h = daily(30);
    expect(due(h, [felt('h', back(1), 'right')])).toBe(false);
    expect(due(h, [felt('h', back(1), undefined, true)])).toBe(false);
    expect(due(h, [felt('h', back(6), 'right')])).toBe(false);
    expect(due(h, [felt('h', back(7), 'right')])).toBe(true);
    expect(due(h, [felt('h', back(7), undefined, true)])).toBe(true);
    // A day with neither does not count.
    expect(due(h, [felt('h', back(1))])).toBe(true);
  });

  it('asks again the day after a level change, and an upgrade level is not held to the first 7 days', () => {
    const h = daily(30, {
      levels: [
        { from: back(30), text: 'Mở sách', reason: 'start' },
        { from: back(1), text: 'Đọc 2 trang', reason: 'upgrade' },
      ],
    });
    expect(due(h, [felt('h', back(3), 'light', true)])).toBe(true);
    expect(due(h, [felt('h', back(1), 'right')])).toBe(false);
  });

  it('asks once a day across all habits', () => {
    const h5 = daily(10);
    const other = makeHabit({ id: 'other', startDate: back(30) });
    expect(due(h5, [felt('other', TODAY, undefined, true)], TODAY, [other])).toBe(false);
    expect(due(h5, [felt('other', TODAY, 'right')], TODAY, [other])).toBe(true);
  });

  it("reads the day's ask from progress.feelAskedOn too, which only today's date blocks", () => {
    const data = makeData({ habits: [daily(30)] });
    const on = (d: DateKey): AppData => ({ ...data, progress: { ...data.progress, feelAskedOn: d } });
    expect(feelAskDue(on(TODAY), habitIn(data, 'h'), TODAY)).toBe(false);
    expect(feelAskDue(on(back(1)), habitIn(data, 'h'), TODAY)).toBe(true);
  });

  it('a same-day shrink or level-up of the habit that was asked keeps the day used for every other habit', () => {
    const ctx = makeCtx();
    const tomorrow = back(-1);
    for (const change of [shrinkHabit, levelUpHabit]) {
      let data = makeData({ habits: [daily(30), makeHabit({ id: 'b', startDate: back(30) })] });
      data = logDay(data, { habitId: 'h', date: TODAY, status: 'done', askFeel: true }, ctx);
      data = change(data, { id: 'h', text: 'Bản khác' }, ctx);
      expect(data.checkIns[`h|${TODAY}`]).not.toHaveProperty('feelAsked');
      expect(feelAskDue(data, habitIn(data, 'b'), TODAY)).toBe(false);
      // The next day both may be asked again.
      expect(feelAskDue(data, habitIn(data, 'b'), tomorrow)).toBe(true);
      expect(feelAskDue(data, habitIn(data, 'h'), tomorrow)).toBe(true);
    }
  });

  it('only for a check-off that is due today: not on bonus or before-start days, nor once today is done', () => {
    expect(due(daily(30, { schedule: { kind: 'weekends' } }))).toBe(false);
    expect(due(makeHabit({ id: 'h', startDate: back(-1) }))).toBe(false);
    expect(due(daily(30), [felt('h', TODAY)])).toBe(false);
    expect(due(daily(30, { lifecycle: 'paused', pauses: [{ from: back(2) }] }))).toBe(false);
    expect(due(daily(30, { lifecycle: 'retired' }))).toBe(false);
  });

  it('asks the day after a same-day shrink: the rating went with the old bar', () => {
    const h = daily(30);
    const yesterday = makeCtx({ today: back(1) });
    let data = makeData({ habits: [h] });
    data = logDay(data, { habitId: 'h', date: back(1), status: 'done', askFeel: true }, yesterday);
    data = { ...data, checkIns: { ...data.checkIns, [`h|${back(1)}`]: felt('h', back(1), 'heavy', true) } };
    data = shrinkHabit(data, { id: 'h', text: 'Chỉ mở sách' }, yesterday);
    expect(feelAskDue(data, habitIn(data, 'h'), TODAY)).toBe(true);
  });

  it('asks the day after a same-day level-up too', () => {
    const h = daily(30);
    const yesterday = makeCtx({ today: back(1) });
    let data = makeData({ habits: [h], checkIns: [felt('h', back(1), 'light', true)] });
    data = levelUpHabit(data, { id: 'h', text: 'Đọc 2 trang' }, yesterday);
    expect(feelAskDue(data, habitIn(data, 'h'), TODAY)).toBe(true);
  });
});
