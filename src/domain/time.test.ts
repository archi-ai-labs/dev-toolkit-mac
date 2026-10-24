import { describe, expect, it } from 'vitest';
import {
  addDays,
  dayRel,
  diffDays,
  isDateKey,
  isLoggable,
  logicalDateOf,
  logicalToday,
  maxDateKey,
  minDateKey,
  minutesOf,
  mondayIndex,
  parseDateKey,
  startDateFor,
  toDateKey,
  weekdayOf,
  weekStart,
} from './time';

// Runs under TZ=Asia/Ho_Chi_Minh and TZ=America/New_York (DST on 2026-03-08 and 2026-11-01).
const local = (y: number, m: number, d: number, h = 0, min = 0) => new Date(y, m - 1, d, h, min);
const hm = (h: number, m = 0) => h * 60 + m;

describe('toDateKey', () => {
  it('reads local calendar components', () => {
    expect(toDateKey(local(2026, 10, 22, 6, 59))).toBe('2026-10-22');
    expect(toDateKey(local(2026, 1, 1, 0, 0))).toBe('2026-01-01');
    expect(toDateKey(local(2026, 12, 31, 23, 59))).toBe('2026-12-31');
  });

  it('at 06:59 in UTC+7 does not return yesterday (toISOString would)', () => {
    const at = new Date('2026-10-22T06:59:00+07:00');
    if (at.getTimezoneOffset() === -420) {
      expect(at.toISOString().slice(0, 10)).toBe('2026-10-21');
      expect(toDateKey(at)).toBe('2026-10-22');
    } else {
      expect(toDateKey(at)).toBe(toDateKey(local(at.getFullYear(), at.getMonth() + 1, at.getDate())));
    }
  });

  it('is stable on DST transition days', () => {
    expect(toDateKey(local(2026, 3, 8, 3, 30))).toBe('2026-03-08');
    expect(toDateKey(local(2026, 11, 1, 1, 30))).toBe('2026-11-01');
  });
});

describe('logicalToday', () => {
  it('counts the hours before dayStart as the previous day', () => {
    expect(logicalToday(local(2026, 10, 22, 0, 40), 240)).toBe('2026-10-21');
    expect(logicalToday(local(2026, 10, 22, 3, 59), 240)).toBe('2026-10-21');
    expect(logicalToday(local(2026, 10, 22, 4, 0), 240)).toBe('2026-10-22');
    expect(logicalToday(local(2026, 10, 22, 23, 59), 240)).toBe('2026-10-22');
  });

  it('crosses month and year ends, and uses midnight when dayStart is 0', () => {
    expect(logicalToday(local(2027, 1, 1, 2, 0), 240)).toBe('2026-12-31');
    expect(logicalToday(local(2026, 3, 1, 1, 0), 240)).toBe('2026-02-28');
    expect(logicalToday(local(2026, 10, 22, 0, 0), 0)).toBe('2026-10-22');
  });
});

describe('addDays / diffDays', () => {
  it('steps across DST days without drifting', () => {
    expect(addDays('2026-03-07', 1)).toBe('2026-03-08');
    expect(addDays('2026-03-08', 1)).toBe('2026-03-09');
    expect(addDays('2026-10-31', 1)).toBe('2026-11-01');
    expect(addDays('2026-11-01', 1)).toBe('2026-11-02');
    expect(addDays('2026-11-02', -2)).toBe('2026-10-31');
    expect(diffDays('2026-03-09', '2026-03-07')).toBe(2);
    expect(diffDays('2026-11-02', '2026-10-31')).toBe(2);
  });

  it('crosses month and year ends', () => {
    expect(addDays('2026-01-31', 1)).toBe('2026-02-01');
    expect(addDays('2026-02-28', 1)).toBe('2026-03-01');
    expect(addDays('2026-12-31', 1)).toBe('2027-01-01');
    expect(addDays('2027-01-01', -1)).toBe('2026-12-31');
    expect(diffDays('2027-01-01', '2026-12-31')).toBe(1);
  });

  it('handles the 2028 leap day', () => {
    expect(addDays('2028-02-28', 1)).toBe('2028-02-29');
    expect(addDays('2028-02-29', 1)).toBe('2028-03-01');
    expect(addDays('2029-02-28', -365)).toBe('2028-02-29');
    expect(diffDays('2028-03-01', '2028-02-28')).toBe(2);
  });

  it('walks a whole year day by day and back', () => {
    let k = '2026-01-01';
    for (let i = 0; i < 365; i++) k = addDays(k, 1);
    expect(k).toBe('2027-01-01');
    expect(diffDays(k, '2026-01-01')).toBe(365);
    expect(addDays(k, -365)).toBe('2026-01-01');
  });

  it('is signed: a − b', () => {
    expect(diffDays('2026-10-21', '2026-10-22')).toBe(-1);
    expect(diffDays('2026-10-22', '2026-10-22')).toBe(0);
  });
});

describe('weekdayOf / mondayIndex / parseDateKey', () => {
  it('uses getDay numbering (0 = Chủ nhật) on civil dates', () => {
    expect(weekdayOf('2026-10-22')).toBe(4); // Thứ Năm
    expect(weekdayOf('2026-10-25')).toBe(0);
    expect(weekdayOf('2026-03-08')).toBe(0);
    expect(weekdayOf('2028-02-29')).toBe(2);
    expect(mondayIndex(1)).toBe(0);
    expect(mondayIndex(0)).toBe(6);
    expect(parseDateKey('2026-10-22')).toEqual({ y: 2026, m: 10, d: 22 });
  });
});

describe('isDateKey', () => {
  it('accepts only real calendar dates in YYYY-MM-DD', () => {
    expect(isDateKey('2026-10-22')).toBe(true);
    expect(isDateKey('2028-02-29')).toBe(true);
    expect(isDateKey('2026-02-29')).toBe(false);
    expect(isDateKey('2026-13-01')).toBe(false);
    expect(isDateKey('2026-04-31')).toBe(false);
    expect(isDateKey('2026-10-00')).toBe(false);
    expect(isDateKey('2026-1-5')).toBe(false);
    expect(isDateKey('2026-10-22T00:00')).toBe(false);
    expect(isDateKey(20261022)).toBe(false);
  });
});

describe('minutesOf / dayRel', () => {
  it('reads local minutes since midnight', () => {
    expect(minutesOf(local(2026, 10, 22, 6, 45))).toBe(405);
    expect(minutesOf(local(2026, 3, 8, 23, 59))).toBe(1439);
  });

  it('orders times inside the logical day', () => {
    expect(dayRel(hm(4), 240)).toBe(0);
    expect(dayRel(hm(23, 30), 240)).toBe(1170);
    expect(dayRel(hm(0, 30), 240)).toBe(1230);
    expect(dayRel(hm(3, 59), 240)).toBe(1439);
    expect(dayRel(hm(0, 30), 240)).toBeGreaterThan(dayRel(hm(23, 30), 240));
    expect(dayRel(hm(6), 0)).toBe(360);
  });
});

describe('isLoggable', () => {
  it('allows today back to backfillDays ago, never the future', () => {
    const today = '2026-10-22';
    expect(isLoggable(today, today, 7)).toBe(true);
    expect(isLoggable('2026-10-15', today, 7)).toBe(true); // 7 days back
    expect(isLoggable('2026-10-14', today, 7)).toBe(false); // 8 days back
    expect(isLoggable('2026-10-23', today, 7)).toBe(false);
    expect(isLoggable('2026-10-21', today, 0)).toBe(false);
  });

  it('counts civil days across DST', () => {
    expect(isLoggable('2026-10-26', '2026-11-02', 7)).toBe(true);
    expect(isLoggable('2026-10-25', '2026-11-02', 7)).toBe(false);
  });
});

describe('startDateFor', () => {
  const today = '2026-10-22';
  it('starts today while the anchor has not ended yet, tomorrow at or after it', () => {
    expect(startDateFor(hm(7, 10), hm(6, 30), today, 240)).toBe(today);
    expect(startDateFor(hm(7, 10), hm(7, 10), today, 240)).toBe('2026-10-23');
    expect(startDateFor(hm(7, 10), hm(9), today, 240)).toBe('2026-10-23');
  });

  it('starts today when the anchor time is unknown', () => {
    expect(startDateFor(undefined, hm(23), today, 240)).toBe(today);
  });

  it('works across midnight inside the logical day', () => {
    // A 00:30 anchor is still ahead at 23:00 (same logical day) but has passed at 01:00.
    expect(startDateFor(hm(0, 30), hm(23), today, 240)).toBe(today);
    expect(startDateFor(hm(0, 30), hm(1), today, 240)).toBe('2026-10-23');
    // An anchor ending past midnight (23:50 + 20 min) wraps to 00:10.
    expect(startDateFor(hm(23, 50) + 20, hm(23, 55), today, 240)).toBe(today);
  });

  it('crosses a month end', () => {
    expect(startDateFor(hm(6), hm(8), '2026-10-31', 240)).toBe('2026-11-01');
  });
});

describe('minDateKey / maxDateKey', () => {
  it('compares keys as dates', () => {
    expect(minDateKey('2026-10-22', '2026-09-30')).toBe('2026-09-30');
    expect(maxDateKey('2026-10-22', '2026-09-30')).toBe('2026-10-22');
  });
});

describe('weekStart', () => {
  it.each([
    ['2026-10-22', '2026-10-19'], // Thursday
    ['2026-10-19', '2026-10-19'], // Monday is its own week start
    ['2026-10-25', '2026-10-19'], // Sunday (CN) ends the week
    ['2027-01-01', '2026-12-28'], // across a year
    ['2026-11-01', '2026-10-26'], // US DST ends that day
    ['2026-03-08', '2026-03-02'], // US DST starts that day
  ])('%s -> %s', (d, monday) => {
    expect(weekStart(d)).toBe(monday);
    expect(weekdayOf(weekStart(d))).toBe(1);
  });
});

describe('logicalDateOf', () => {
  it('reads the wall clock at the given offset, not the device zone', () => {
    // 18:30Z is 01:30 on 19/10 in UTC+7: before the 04:00 day start, so still the 18th.
    expect(logicalDateOf('2026-10-18T18:30:00.000Z', 420, 240)).toBe('2026-10-18');
    expect(logicalDateOf('2026-10-18T18:30:00.000Z', 0, 240)).toBe('2026-10-18');
    expect(logicalDateOf('2026-10-18T21:30:00.000Z', 420, 240)).toBe('2026-10-19');
  });

  it('handles a negative offset and the day start edge', () => {
    // 03:59 and 04:00 local in UTC−4.
    expect(logicalDateOf('2026-10-19T07:59:00.000Z', -240, 240)).toBe('2026-10-18');
    expect(logicalDateOf('2026-10-19T08:00:00.000Z', -240, 240)).toBe('2026-10-19');
    expect(logicalDateOf('2026-10-19T00:00:00.000Z', 0, 0)).toBe('2026-10-19');
  });

  it('is undefined for a string Date.parse cannot read', () => {
    expect(logicalDateOf('tối qua', 420, 240)).toBeUndefined();
    expect(logicalDateOf('', 0, 240)).toBeUndefined();
  });
});
