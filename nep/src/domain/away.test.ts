import { describe, expect, it } from 'vitest';
import { awaySpan, withPause } from './away';
import { markAway } from './commands';
import { calendarCells, pendingConfirmations, rhythm } from './rhythm';
import { TODAY, back, checkIn, doneRange, makeCtx, makeData, makeHabit, makePlan } from './testFactories';
import type { AppData } from './types';

const read = makeHabit({ id: 'read', startDate: back(60) });
const write = makeHabit({ id: 'write', startDate: back(60) });

/** Both habits done every day up to `silent` days ago, then nothing. */
function away(silent: number, over: Partial<Parameters<typeof makeData>[0]> = {}): AppData {
  return makeData({
    habits: [read, write],
    checkIns: [...doneRange('read', back(40), back(silent + 1)), ...doneRange('write', back(40), back(silent + 1))],
    ...over,
  });
}

describe('awaySpan', () => {
  it('finds the silent days before today once there are three of them', () => {
    expect(awaySpan(away(2), TODAY)).toBeNull();
    expect(awaySpan(away(3), TODAY)).toEqual({ from: back(3), to: TODAY, days: 3 });
    expect(awaySpan(away(9), TODAY)).toEqual({ from: back(9), to: TODAY, days: 9 });
  });

  it('counts a day with any log, a plan event included, as a day the user was there', () => {
    const one = away(9, {
      checkIns: [...doneRange('read', back(40), back(10)), checkIn('write', back(4), 'skipped')],
    });
    expect(awaySpan(one, TODAY)).toEqual({ from: back(3), to: TODAY, days: 3 });
    const plan = makePlan({ id: 'p', events: [{ date: back(2), at: `${back(2)}T01:00:00.000Z`, type: 'avoided' }] });
    expect(awaySpan(away(9, { plans: [plan] }), TODAY)).toBeNull();
  });

  it('needs something left to answer: silent days that were all off the schedule are no absence', () => {
    // Saturday 2026-10-17 to Monday 2026-10-19 for weekday habits, with Monday logged.
    const weekdays = makeHabit({ id: 'w', startDate: back(60), schedule: { kind: 'weekdays' } });
    const data = makeData({ habits: [weekdays], checkIns: [checkIn('w', '2026-10-16', 'done'), ...doneRange('w', '2026-10-19', back(1))] });
    expect(awaySpan(data, TODAY)).toBeNull();
  });

  it('starts no earlier than the first habit and ignores paused and retired habits', () => {
    const fresh = makeHabit({ id: 'f', startDate: back(4) });
    expect(awaySpan(makeData({ habits: [fresh] }), TODAY)).toEqual({ from: back(4), to: TODAY, days: 4 });
    const paused = makeHabit({ id: 'p', startDate: back(30), lifecycle: 'paused', pauses: [{ from: back(20) }] });
    expect(awaySpan(makeData({ habits: [paused] }), TODAY)).toBeNull();
  });
});

describe('markAway', () => {
  it('turns the stretch into a past pause: nothing asked again, no missed twice, the days drawn as paused', () => {
    const data = away(9);
    expect(rhythm(read, data.checkIns, TODAY, 7).state).toBe('unconfirmed');
    const next = markAway(data, { from: back(9), to: TODAY }, makeCtx());
    const h = next.habits.read;
    if (!h) throw new Error('missing habit');
    expect(h.lifecycle).toBe('active');
    expect(h.pauses).toEqual([{ from: back(9), to: TODAY }]);
    expect(pendingConfirmations(next, TODAY)).toEqual([]);
    expect(rhythm(h, next.checkIns, TODAY, 7).state).toBe('onTrack');
    const week = calendarCells(h, next.checkIns, TODAY, 7, 1);
    expect(week.filter((c) => c.date < TODAY).every((c) => c.paused)).toBe(true);
    expect(week.find((c) => c.isToday)?.paused).toBe(false);
    expect(awaySpan(next, TODAY)).toBeNull();
  });

  it('marking the same stretch again adds nothing, and a habit started inside it is paused from its start', () => {
    const late = makeHabit({ id: 'late', startDate: back(5) });
    const data = away(9, { habits: [read, write, late] });
    const once = markAway(data, { from: back(9), to: TODAY }, makeCtx());
    const twice = markAway(once, { from: back(6), to: TODAY }, makeCtx());
    expect(twice.habits.read?.pauses).toEqual([{ from: back(9), to: TODAY }]);
    expect(twice.habits.late?.pauses).toEqual([{ from: back(5), to: TODAY }]);
  });

  it('the next day, the marked stretch is accounted for: one silent day is left to the per-day card', () => {
    const marked = markAway(away(9), { from: back(9), to: TODAY }, makeCtx());
    expect(awaySpan(marked, back(-1))).toBeNull();
    expect(awaySpan(marked, back(-3))).toEqual({ from: TODAY, to: back(-3), days: 3 });
  });

  it('covers an absence of any length, so no older silent day is left for "missed twice"', () => {
    const old = makeHabit({ id: 'old', startDate: back(400) });
    const data = makeData({ habits: [old], checkIns: doneRange('old', back(400), back(201)) });
    const span = awaySpan(data, TODAY);
    expect(span).toEqual({ from: back(200), to: TODAY, days: 200 });
    const next = markAway(data, { from: back(200), to: TODAY }, makeCtx());
    expect(rhythm(next.habits.old ?? old, next.checkIns, TODAY, 7).state).toBe('onTrack');
  });

  it('a habit paused during the stretch gets the days before its pause began', () => {
    const paused = makeHabit({ id: 'p', startDate: back(60), lifecycle: 'paused', pauses: [{ from: back(4) }] });
    const next = markAway(away(9, { habits: [read, write, paused] }), { from: back(9), to: TODAY }, makeCtx());
    expect(next.habits.p?.pauses).toEqual([{ from: back(9), to: back(4) }, { from: back(4) }]);
    expect(next.habits.p?.lifecycle).toBe('paused');
  });

  it('refuses a stretch that is empty or reaches past today', () => {
    expect(() => markAway(away(9), { from: TODAY, to: TODAY }, makeCtx())).toThrow();
    expect(() => markAway(away(9), { from: back(3), to: back(-1) }, makeCtx())).toThrow();
  });
});

describe('withPause', () => {
  it('joins touching and overlapping pauses and keeps an open one last', () => {
    expect(withPause([{ from: back(20), to: back(10) }], back(10), back(5))).toEqual([{ from: back(20), to: back(5) }]);
    expect(withPause([{ from: back(20), to: back(10) }], back(15), back(12))).toEqual([{ from: back(20), to: back(10) }]);
    expect(withPause([{ from: back(3) }, { from: back(30), to: back(25) }], back(10), back(5))).toEqual([
      { from: back(30), to: back(25) },
      { from: back(10), to: back(5) },
      { from: back(3) },
    ]);
  });
});
