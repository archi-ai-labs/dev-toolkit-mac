import { describe, expect, it } from 'vitest';
import { entry, habit } from './__fixtures__/builders';
import {
  covers,
  currentLevel,
  entryScheduledOn,
  intersectSchedules,
  isPaused,
  isScheduled,
  normalizeSchedule,
  sameSchedule,
  scheduleDays,
  scheduleOn,
} from './schedule';
import type { Schedule } from './types';

const daily: Schedule = { kind: 'daily' };
const weekdays: Schedule = { kind: 'weekdays' };
const weekends: Schedule = { kind: 'weekends' };
const custom = (...days: (0 | 1 | 2 | 3 | 4 | 5 | 6)[]): Schedule => ({ kind: 'custom', days });
const sorted = (s: ReadonlySet<number>) => [...s].sort((a, b) => a - b);

// 2026-10-19 is a Monday (T2); 2026-10-24/25 are T7/CN.
describe('scheduleDays', () => {
  it('expands each kind to getDay numbers', () => {
    expect(sorted(scheduleDays(daily))).toEqual([0, 1, 2, 3, 4, 5, 6]);
    expect(sorted(scheduleDays(weekdays))).toEqual([1, 2, 3, 4, 5]);
    expect(sorted(scheduleDays(weekends))).toEqual([0, 6]);
    expect(sorted(scheduleDays(custom(1, 3, 5)))).toEqual([1, 3, 5]);
  });
});

describe('covers', () => {
  it('lists the habit days the anchor misses, ascending', () => {
    expect(covers(daily, weekdays)).toEqual({ ok: true, gap: [] });
    expect(covers(weekdays, daily)).toEqual({ ok: false, gap: [0, 6] });
    expect(covers(weekdays, weekends)).toEqual({ ok: false, gap: [0, 6] });
    expect(covers(custom(1, 3, 5), weekdays)).toEqual({ ok: false, gap: [2, 4] });
    expect(covers(weekdays, custom(1, 3, 5))).toEqual({ ok: true, gap: [] });
    expect(covers(weekends, custom(6, 0))).toEqual({ ok: true, gap: [] });
  });
});

describe('intersectSchedules / normalizeSchedule', () => {
  it('normalises the shared days', () => {
    expect(intersectSchedules(daily, daily)).toEqual(daily);
    expect(intersectSchedules(daily, weekdays)).toEqual(weekdays);
    expect(intersectSchedules(weekdays, daily)).toEqual(weekdays);
    expect(intersectSchedules(daily, custom(0, 6))).toEqual(weekends);
    expect(intersectSchedules(custom(0, 1, 2, 3, 4, 5, 6), daily)).toEqual(daily);
    expect(intersectSchedules(weekdays, custom(0, 1, 2))).toEqual(custom(1, 2));
    expect(intersectSchedules(custom(1, 2, 3, 4, 5, 6), custom(5, 4, 3, 2, 1))).toEqual(weekdays);
  });

  it('is null when nothing is shared', () => {
    expect(intersectSchedules(weekdays, weekends)).toBeNull();
    expect(normalizeSchedule([])).toBeNull();
  });

  it('sorts and dedupes custom days', () => {
    expect(normalizeSchedule([5, 1, 5, 3])).toEqual(custom(1, 3, 5));
  });

  it('compares schedules by their days', () => {
    expect(sameSchedule(custom(1, 2, 3, 4, 5), weekdays)).toBe(true);
    expect(sameSchedule(daily, weekdays)).toBe(false);
  });
});

describe('effective-dated lookups', () => {
  const h = habit('h', {
    startDate: '2026-10-01',
    schedules: [
      { from: '2026-10-01', value: daily },
      { from: '2026-10-10', value: weekdays },
      { from: '2026-10-20', value: custom(0) },
    ],
    levels: [
      { from: '2026-10-01', text: 'Đọc 5 trang', reason: 'start' },
      { from: '2026-10-12', text: 'Mở sách, đọc 1 trang', reason: 'shrink' },
      { from: '2026-10-21', text: 'Đọc 2 trang', reason: 'upgrade' },
    ],
  });

  it('scheduleOn picks the last schedule with from <= d', () => {
    expect(scheduleOn(h, '2026-10-01')).toEqual(daily);
    expect(scheduleOn(h, '2026-10-09')).toEqual(daily);
    expect(scheduleOn(h, '2026-10-10')).toEqual(weekdays);
    expect(scheduleOn(h, '2026-10-19')).toEqual(weekdays);
    expect(scheduleOn(h, '2026-10-20')).toEqual(custom(0));
    expect(scheduleOn(h, '2026-09-01')).toEqual(daily); // before the first: the first
  });

  it('currentLevel changes on the day of a shrink or upgrade', () => {
    expect(currentLevel(h, '2026-10-11').text).toBe('Đọc 5 trang');
    expect(currentLevel(h, '2026-10-12')).toMatchObject({ text: 'Mở sách, đọc 1 trang', reason: 'shrink' });
    expect(currentLevel(h, '2026-10-20').reason).toBe('shrink');
    expect(currentLevel(h, '2026-10-21').reason).toBe('upgrade');
  });

  it('isScheduled follows the schedule in force on each day', () => {
    expect(isScheduled(h, '2026-10-04')).toBe(true); // Sunday under daily
    expect(isScheduled(h, '2026-10-11')).toBe(false); // Sunday under weekdays
    expect(isScheduled(h, '2026-10-12')).toBe(true); // Monday under weekdays
    expect(isScheduled(h, '2026-10-20')).toBe(false); // Tuesday under custom [CN]
    expect(isScheduled(h, '2026-10-25')).toBe(true); // Sunday under custom [CN]
  });
});

describe('pauses', () => {
  const h = habit('h', {
    startDate: '2026-10-01',
    pauses: [{ from: '2026-10-05', to: '2026-10-08' }, { from: '2026-10-20' }],
  });

  it('pause `to` is exclusive and an open pause lasts', () => {
    expect(isPaused(h, '2026-10-04')).toBe(false);
    expect(isPaused(h, '2026-10-05')).toBe(true);
    expect(isPaused(h, '2026-10-07')).toBe(true);
    expect(isPaused(h, '2026-10-08')).toBe(false);
    expect(isPaused(h, '2026-10-19')).toBe(false);
    expect(isPaused(h, '2026-10-20')).toBe(true);
    expect(isPaused(h, '2030-01-01')).toBe(true);
  });

  it('a paused day is not scheduled', () => {
    expect(isScheduled(h, '2026-10-06')).toBe(false);
    expect(isScheduled(h, '2026-10-08')).toBe(true);
  });
});

describe('isScheduled edges', () => {
  it('is false before startDate and for retired habits', () => {
    const h = habit('h', { startDate: '2026-10-10' });
    expect(isScheduled(h, '2026-10-09')).toBe(false);
    expect(isScheduled(h, '2026-10-10')).toBe(true);
    expect(isScheduled({ ...h, lifecycle: 'retired' }, '2026-10-12')).toBe(false);
  });
});

describe('entryScheduledOn', () => {
  it('uses the entry schedule and the date weekday', () => {
    const e = entry('e', { schedule: weekdays });
    expect(entryScheduledOn(e, '2026-10-23')).toBe(true); // Friday
    expect(entryScheduledOn(e, '2026-10-24')).toBe(false); // Saturday
    expect(entryScheduledOn({ ...e, schedule: weekends }, '2026-10-25')).toBe(true);
  });
});
