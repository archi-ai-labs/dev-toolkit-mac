import { describe, expect, it } from 'vitest';
import { reminderAskDue, reminderIcs, reminderMin } from './reminder';
import { TODAY, back, makeData, makeHabit, sleep } from './testFactories';

describe('reminderMin', () => {
  it('is the time the user set, else 30 minutes before bed, else 21:30', () => {
    const data = makeData({ entries: [sleep({ timeMin: 23 * 60 })] });
    expect(reminderMin(data)).toEqual({ min: 22 * 60 + 30, beforeBed: true });
    expect(reminderMin({ ...data, settings: { ...data.settings, reminderMin: 20 * 60 } })).toEqual({ min: 1200, beforeBed: false });
    expect(reminderMin(makeData({ entries: [] }))).toEqual({ min: 21 * 60 + 30, beforeBed: false });
    expect(reminderMin(makeData({ entries: [sleep({ timeMin: 15 })] })).min).toBe(1425);
  });
});

describe('reminderAskDue', () => {
  const onboarded = (startDate: string) => {
    const d = makeData({ habits: [makeHabit({ id: 'h', startDate })] });
    return { ...d, progress: { ...d.progress, onboardingStep: 'done' as const } };
  };

  it('asks once the first habit is three days old, and never again once answered or set', () => {
    expect(reminderAskDue(onboarded(back(2)), TODAY, false)).toBe(false);
    const due = onboarded(back(3));
    expect(reminderAskDue(due, TODAY, false)).toBe(true);
    expect(reminderAskDue(due, TODAY, true)).toBe(false);
    expect(reminderAskDue({ ...due, progress: { ...due.progress, reminderAskedOn: back(1) } }, TODAY, false)).toBe(false);
    expect(reminderAskDue({ ...due, settings: { ...due.settings, reminderMin: 1290 } }, TODAY, false)).toBe(false);
  });
});

describe('reminderIcs', () => {
  it('writes one daily event at floating local time with an alert, in CRLF lines of at most 75 octets', () => {
    const ics = reminderIcs({
      min: 21 * 60 + 30,
      today: TODAY,
      now: '2026-10-22T03:00:00.000Z',
      createdAt: '2026-10-01T01:00:00.000Z',
      title: 'Ghi lại hôm nay trong Nếp, mỗi tối; nhé',
      note: 'Mở Nếp từ màn hình chính',
    });
    expect(ics.endsWith('END:VCALENDAR\r\n')).toBe(true);
    expect(ics.split('\r\n').every((l) => new TextEncoder().encode(l).length <= 75)).toBe(true);
    const unfolded = ics.replace(/\r\n /g, '');
    expect(unfolded).toContain('\r\nUID:nep-reminder-20261001010000000@nep.app\r\n');
    expect(unfolded).toContain('\r\nDTSTAMP:20261022T030000Z\r\n');
    expect(unfolded).toContain('\r\nDTSTART:20261022T213000\r\n');
    expect(unfolded).toContain('\r\nRRULE:FREQ=DAILY\r\n');
    expect(unfolded).toContain('\r\nSUMMARY:Ghi lại hôm nay trong Nếp\\, mỗi tối\\; nhé\r\n');
    expect(unfolded).toContain('BEGIN:VALARM\r\nACTION:DISPLAY\r\n');
    expect(unfolded).toContain('\r\nTRIGGER:-PT0M\r\n');
    expect(unfolded).toContain('\r\nSEQUENCE:29877300\r\n');
    expect(unfolded).toContain('\r\nDESCRIPTION:Mở Nếp từ màn hình chính\r\n');
    expect(unfolded).not.toContain('URL:');
    expect(unfolded).not.toContain('METHOD:');
    expect(ics).not.toMatch(/[^\r]\n/);
  });
});
