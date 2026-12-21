import { describe, expect, it } from 'vitest';
import {
  formatCompound,
  formatDateLong,
  formatDateNumeric,
  formatDateShort,
  formatDayMonth,
  formatGap,
  formatMin,
  formatSleep,
  parseHHmm,
  relativeDays,
  scheduleLabel,
  weekdayList,
  weekdayName,
  weekdayShort,
} from './format';

describe('formatMin / parseHHmm', () => {
  it('formats minutes since midnight as HH:mm', () => {
    expect(formatMin(0)).toBe('00:00');
    expect(formatMin(405)).toBe('06:45');
    expect(formatMin(1439)).toBe('23:59');
  });

  it('wraps values outside one day', () => {
    expect(formatMin(1450)).toBe('00:10');
    expect(formatMin(-30)).toBe('23:30');
  });

  it('parses H:mm and HH:mm', () => {
    expect(parseHHmm('06:45')).toBe(405);
    expect(parseHHmm('6:45')).toBe(405);
    expect(parseHHmm(' 23:59 ')).toBe(1439);
    expect(parseHHmm('00:00')).toBe(0);
  });

  it('rejects anything else', () => {
    for (const s of ['', '24:00', '12:60', '6h45', '645', '06:5', 'ab:cd', '06:45:00']) {
      expect(parseHHmm(s), s).toBeUndefined();
    }
  });

  it('round-trips every minute of the day', () => {
    for (let m = 0; m < 1440; m++) expect(parseHHmm(formatMin(m))).toBe(m);
  });
});

describe('dates', () => {
  it('long form for the home header', () => {
    expect(formatDateLong('2026-10-22')).toBe('Thứ Năm, 22 tháng 10');
    expect(formatDateLong('2026-10-25')).toBe('Chủ nhật, 25 tháng 10');
    expect(formatDateLong('2026-11-02')).toBe('Thứ Hai, 2 tháng 11');
  });

  it('short form for calendar cells and backfill rows', () => {
    expect(formatDateShort('2026-10-21')).toBe('Thứ Tư 21/10');
    expect(formatDateShort('2026-11-01')).toBe('Chủ nhật 01/11');
  });

  it('numeric form for the import preview', () => {
    expect(formatDateNumeric('2026-10-21')).toBe('21/10/2026');
    expect(formatDateNumeric('2028-02-29')).toBe('29/02/2028');
  });

  it('day and month for the review week bounds', () => {
    expect(formatDayMonth('2026-10-12')).toBe('12/10');
    expect(formatDayMonth('2026-10-18')).toBe('18/10');
    expect(formatDayMonth('2027-01-03')).toBe('03/01');
  });

  it('does not depend on the local time zone or DST', () => {
    // 2026-03-08 and 2026-11-01 are US DST switch days.
    expect(formatDateShort('2026-03-08')).toBe('Chủ nhật 08/03');
    expect(formatDateShort('2026-11-01')).toBe('Chủ nhật 01/11');
  });
});

describe('weekdays', () => {
  it('short and spoken names', () => {
    expect([1, 2, 3, 4, 5, 6, 0].map((w) => weekdayShort(w as 0))).toEqual(['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN']);
    expect(weekdayName(1)).toBe('thứ Hai');
    expect(weekdayName(6)).toBe('thứ Bảy');
    expect(weekdayName(0)).toBe('Chủ nhật');
  });

  it('lists days Monday first with "và" before the last', () => {
    expect(weekdayList([6, 0])).toBe('thứ Bảy và Chủ nhật');
    expect(weekdayList([0, 6])).toBe('thứ Bảy và Chủ nhật');
    expect(weekdayList([5, 1, 3])).toBe('thứ Hai, thứ Tư và thứ Sáu');
    expect(weekdayList([2])).toBe('thứ Ba');
    expect(weekdayList([3, 3])).toBe('thứ Tư');
    expect(weekdayList([])).toBe('');
  });
});

describe('scheduleLabel', () => {
  it('names the fixed schedules', () => {
    expect(scheduleLabel({ kind: 'daily' })).toBe('Hằng ngày');
    expect(scheduleLabel({ kind: 'weekdays' })).toBe('Ngày làm việc');
    expect(scheduleLabel({ kind: 'weekends' })).toBe('Cuối tuần');
  });

  it('lists custom days Monday first, CN last', () => {
    expect(scheduleLabel({ kind: 'custom', days: [1, 3, 5] })).toBe('T2, T4, T6');
    expect(scheduleLabel({ kind: 'custom', days: [0, 2] })).toBe('T3, CN');
  });
});

describe('durations', () => {
  it('compressed gaps round to the nearest half hour', () => {
    expect(formatGap(300)).toBe('5 tiếng');
    expect(formatGap(150)).toBe('2 tiếng rưỡi');
    expect(formatGap(45)).toBe('45 phút');
    expect(formatGap(60)).toBe('1 tiếng');
    expect(formatGap(125)).toBe('2 tiếng');
    expect(formatGap(140)).toBe('2 tiếng rưỡi');
  });

  it('sleep band', () => {
    expect(formatSleep(420)).toBe('khoảng 7 tiếng');
    expect(formatSleep(450)).toBe('khoảng 7 tiếng rưỡi');
    expect(formatSleep(20)).toBe('khoảng 20 phút');
  });
});

describe('formatCompound', () => {
  it('uses a decimal comma, one decimal from 1 up and two below', () => {
    expect(formatCompound(1.01 ** 365)).toBe('37,8');
    expect(formatCompound(0.99 ** 365)).toBe('0,03');
    expect(formatCompound(37.78)).toBe('37,8');
    expect(formatCompound(0.0255)).toBe('0,03');
    expect(formatCompound(1)).toBe('1,0');
  });
});

describe('relativeDays', () => {
  it('says today, yesterday, or n days ago', () => {
    expect(relativeDays(0)).toBe('hôm nay');
    expect(relativeDays(1)).toBe('hôm qua');
    expect(relativeDays(16)).toBe('16 ngày trước');
  });

  it('never shows a negative count', () => {
    expect(relativeDays(-2)).toBe('hôm nay');
  });
});
