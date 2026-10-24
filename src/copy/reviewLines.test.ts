import { describe, expect, it } from 'vitest';
import type { HabitWeek, LevelAdvice, WeekHabitRow } from '../domain/types';
import { habitWeekLine, planWeekLine, recentFeelsText, type PlanWeekFacts } from './reviewLines';
import { vi } from './vi';

// SPEC §14.7 "copy/reviewLines.ts": every branch of the three R1 / Mức line builders, plus the rules
// any reflection line keeps (copy.test.ts runs the full copy lint over the vi strings they splice).

const r = vi.review;

const week = (over: Partial<HabitWeek> = {}): HabitWeek => ({
  state: 'counted',
  done: 0,
  considered: 0,
  unconfirmed: 0,
  skipped: 0,
  recoveries: 0,
  ...over,
});
const row = (
  w: Partial<HabitWeek> = {},
  rhythm: WeekHabitRow['rhythm'] = 'onTrack',
  advice: LevelAdvice | null = null,
): Pick<WeekHabitRow, 'week' | 'rhythm' | 'advice'> => ({ week: week(w), rhythm, advice });
const plan = (over: Partial<PlanWeekFacts> = {}): PlanWeekFacts => ({
  avoided: 0,
  notes: [],
  logged: false,
  reviewDue: false,
  checkDue: false,
  ...over,
});

const upgrade: LevelAdvice = { kind: 'upgrade', reason: 'steady', done: 13, window: 14 };
const cue: LevelAdvice = { kind: 'cue' };

describe('recentFeelsText', () => {
  it('counts per feel in the order light, right, heavy, leaving out the zero ones', () => {
    expect(recentFeelsText(['right', 'light', 'light'])).toBe('nhẹ quá 2 lần, vừa sức 1 lần');
    expect(recentFeelsText(['heavy', 'light'])).toBe('nhẹ quá 1 lần, nặng quá 1 lần');
    expect(recentFeelsText(['right'])).toBe('vừa sức 1 lần');
  });

  it('reads as the end of the Mức recent line', () => {
    expect(vi.habit.feel.recent(recentFeelsText(['heavy', 'heavy', 'right']))).toBe(
      'Gần đây bạn thấy cường độ này vừa sức 1 lần, nặng quá 2 lần.',
    );
  });

  it('is empty for no feel (the caller shows no line then)', () => {
    expect(recentFeelsText([])).toBe('');
  });
});

describe('habitWeekLine sentence 1', () => {
  it('paused wins over everything, and nothing follows it', () => {
    expect(habitWeekLine(row({ state: 'paused', done: 2, recoveries: 1 }, 'missedTwice', cue))).toBe(r.habit.paused);
  });

  it('missed twice comes next, with no second sentence (the amber advice is the only advice)', () => {
    expect(habitWeekLine(row({ done: 3, considered: 5, recoveries: 1 }, 'missedTwice', cue))).toBe(r.habit.nowMissedTwice);
  });

  it('no schedule in the week', () => {
    expect(habitWeekLine(row({ state: 'noSchedule' }))).toBe(r.habit.noSchedule);
  });

  it('the done days of the week, never against a denominator', () => {
    expect(habitWeekLine(row({ done: 9, considered: 9 }))).toBe('Đã làm 9 lần trong tuần qua.');
    expect(habitWeekLine(row({ done: 1, considered: 7 }))).toBe('Đã làm 1 lần trong tuần qua.');
  });

  it('considered days with no done day', () => {
    expect(habitWeekLine(row({ considered: 3 }))).toBe(r.habit.none);
  });

  it('nothing answered at all', () => {
    expect(habitWeekLine(row({ unconfirmed: 2 }))).toBe(r.habit.unlogged);
  });

  it('a week of rest days says so, not that it had no schedule or nothing logged', () => {
    expect(habitWeekLine(row({ skipped: 7 }))).toBe(r.habit.rested);
    expect(habitWeekLine(row({ skipped: 4, unconfirmed: 3 }))).toBe(r.habit.restedPart);
    // A done or missed day still leads.
    expect(habitWeekLine(row({ done: 2, considered: 2, skipped: 5 }))).toBe('Đã làm 2 lần trong tuần qua.');
    expect(habitWeekLine(row({ considered: 1, skipped: 6 }))).toBe(r.habit.none);
  });

  it('a counted week with nothing to count yet: today is its only scheduled day, still open', () => {
    expect(habitWeekLine(row())).toBe(r.habit.onlyToday);
    expect(habitWeekLine(row({}, 'onTrack', cue))).toBe(`${r.habit.onlyToday} ${r.habit.adviceCue}`);
  });
});

describe('habitWeekLine sentence 2', () => {
  it('a cue advice adds the reanchor hint', () => {
    expect(habitWeekLine(row({ done: 4, considered: 7, recoveries: 2 }, 'missedOnce', cue))).toBe(
      'Đã làm 4 lần trong tuần qua. Có thể thử gắn thói quen này sau một việc khác.',
    );
  });

  it('otherwise the recoveries, when there were any', () => {
    expect(habitWeekLine(row({ done: 6, considered: 7, recoveries: 1 }))).toBe(
      'Đã làm 6 lần trong tuần qua. Đã quay lại ngay sau khi lỡ: 1 lần.',
    );
    expect(habitWeekLine(row({ done: 6, considered: 6 }))).toBe('Đã làm 6 lần trong tuần qua.');
  });

  it('upgrade and shrink advice never become text: they are the button under the row', () => {
    expect(habitWeekLine(row({ done: 7, considered: 7 }, 'onTrack', upgrade))).toBe('Đã làm 7 lần trong tuần qua.');
    expect(habitWeekLine(row({ done: 2, considered: 4 }, 'missedOnce', { kind: 'shrink' }))).toBe(
      'Đã làm 2 lần trong tuần qua.',
    );
  });
});

describe('planWeekLine', () => {
  it('avoidances, slip notes and the plan pointer, in that order', () => {
    expect(planWeekLine(plan({ avoided: 2, notes: ['mệt sau giờ làm', 'vừa ăn tối xong'], checkDue: true }))).toBe(
      'Đã tránh 2 lần trong tuần qua. Lúc lỡ làm: mệt sau giờ làm; vừa ăn tối xong. Hai lần gần đây đều lỡ làm. Mở để chỉnh kế hoạch.',
    );
  });

  it('the check pointer wins over the review pointer', () => {
    expect(planWeekLine(plan({ checkDue: true, reviewDue: true }))).toBe('Hai lần gần đây đều lỡ làm. Mở để chỉnh kế hoạch.');
    expect(planWeekLine(plan({ avoided: 1, reviewDue: true }))).toBe(
      'Đã tránh 1 lần trong tuần qua. Đến lúc nhìn lại kế hoạch này.',
    );
  });

  it('a note the user ended with a full stop is not doubled, and an empty note is skipped', () => {
    expect(planWeekLine(plan({ notes: ['vừa ăn tối xong.', '  '] }))).toBe('Lúc lỡ làm: vừa ăn tối xong.');
  });

  it('no avoidance is mentioned when there was none: the bad act is never counted', () => {
    expect(planWeekLine(plan({ notes: ['mệt'] }))).toBe('Lúc lỡ làm: mệt.');
  });

  it('says the week was quiet when nothing applies', () => {
    expect(planWeekLine(plan())).toBe(r.plan.quiet);
    expect(planWeekLine(plan({ logged: false }))).toBe(r.plan.quiet);
  });

  it('a week with only slips and no note says something was logged, never how many', () => {
    expect(planWeekLine(plan({ logged: true }))).toBe(r.plan.logged);
    expect(r.plan.logged).not.toMatch(/\d/u);
    // Anything else that applies says more than that.
    expect(planWeekLine(plan({ logged: true, reviewDue: true }))).toBe('Đến lúc nhìn lại kế hoạch này.');
  });
});

describe('every line keeps the reflection rules', () => {
  const lines = [
    ...[
      row({ state: 'paused' }),
      row({}, 'missedTwice'),
      row({ state: 'noSchedule' }),
      row({ done: 5, considered: 6, recoveries: 1 }),
      row({ done: 5, considered: 7 }, 'missedOnce', cue),
      row({ considered: 2 }, 'missedOnce', cue),
      row({ unconfirmed: 1 }),
      row({ skipped: 3 }),
      row({ skipped: 3, unconfirmed: 2 }, 'unconfirmed', cue),
      row(),
    ].map(habitWeekLine),
    planWeekLine(plan()),
    planWeekLine(plan({ logged: true })),
    planWeekLine(plan({ avoided: 3, notes: ['a.', 'b!'], reviewDue: true })),
    recentFeelsText(['light', 'right', 'heavy']),
  ];

  it.each(lines)('"%s"', (line) => {
    expect(line).not.toMatch(/\.\.|\s{2}|^\s|\s$/u);
    expect(line).not.toMatch(/%|trong 7|\d+\s*\/\s*\d+/u);
    expect(line).not.toMatch(/ — | · /u);
  });
});
