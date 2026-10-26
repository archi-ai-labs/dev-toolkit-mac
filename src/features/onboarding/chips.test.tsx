import { describe, expect, it } from 'vitest';
import { vi as copy } from '../../copy/vi';
import type { ScorecardEntry } from '../../domain/types';
import { caretMinute, chipByKey, chipGroups, chipsFor, dayPartAt } from './chips';

const at = (h: number, m = 0) => h * 60 + m;
const chip = copy.onboarding.chips;

function entry(id: string, label: string, timeMin?: number, role?: ScorecardEntry['role']): ScorecardEntry {
  return {
    id,
    order: 0,
    role,
    label,
    kind: 'action',
    timeMin,
    schedule: { kind: 'daily' },
    rating: null,
    createdAt: '2026-10-22T00:00:00.000Z',
    updatedAt: '2026-10-22T00:00:00.000Z',
  };
}

describe('dayPartAt', () => {
  it('splits the day at 11:00 and 17:00', () => {
    expect(dayPartAt(at(6, 30), 240)).toBe('morning');
    expect(dayPartAt(at(10, 59), 240)).toBe('morning');
    expect(dayPartAt(at(11), 240)).toBe('work');
    expect(dayPartAt(at(17), 240)).toBe('work');
    expect(dayPartAt(at(17, 1), 240)).toBe('evening');
  });

  it('counts the hours after midnight, before the logical day starts, as evening', () => {
    expect(dayPartAt(at(0, 30), 240)).toBe('evening');
    expect(dayPartAt(at(3, 59), 240)).toBe('evening');
    expect(dayPartAt(at(4), 240)).toBe('morning');
  });
});

describe('caretMinute', () => {
  const day = [entry('w', 'wake', at(6, 30), 'wake'), entry('a', 'a'), entry('b', 'b', at(12)), entry('c', 'c')];

  it("uses the caret entry's own time", () => {
    expect(caretMinute(day, 'b')).toBe(at(12));
  });

  it('falls back to the last known time above the caret', () => {
    expect(caretMinute(day, 'a')).toBe(at(6, 30));
    expect(caretMinute(day, 'c')).toBe(at(12));
  });

  it('is undefined when nothing above has a time', () => {
    expect(caretMinute([entry('x', 'x')], 'x')).toBeUndefined();
    expect(caretMinute(day, 'missing')).toBeUndefined();
  });
});

describe('chipsFor', () => {
  it('follows the caret into the evening set', () => {
    const day = [entry('w', 'wake', at(6, 30), 'wake'), entry('h', chip.arriveHome.label, at(18, 30))];
    const keys = chipsFor(day, 'h', 240).map((c) => c.key);
    expect(keys).toContain('dinner');
    expect(keys).not.toContain('morningMeeting');
    expect(keys).not.toContain('arriveHome');
  });

  it('hides chips already in the day, ignoring case and accents', () => {
    // foldVi makes the unaccented, lower-case spelling equal to the chip label.
    const typed = 'danh rang';
    const day = [entry('w', 'wake', at(6, 30), 'wake'), entry('t', typed)];
    const keys = chipsFor(day, 't', 240).map((c) => c.key);
    expect(keys).toContain('alarmOff');
    expect(keys).not.toContain('brushTeeth');
  });

  it('defaults to the morning set when no time is known', () => {
    expect(chipsFor([entry('x', 'x')], 'x', 240).map((c) => c.key)).toContain('alarmOff');
  });
});

describe('chipGroups', () => {
  it('lists every chip once, under the first part it fits, minus what is in the day', () => {
    const day = [entry('w', 'wake', at(6, 30), 'wake'), entry('c', chip.makeCoffee.label)];
    const groups = chipGroups(day);
    const keys = groups.flatMap((g) => g.chips.map((c) => c.key));
    expect(new Set(keys).size).toBe(keys.length);
    expect(keys).not.toContain('makeCoffee');
    const work = groups.find((g) => g.part === 'work')?.chips.map((c) => c.key);
    expect(work).toEqual(['lunch', 'closeLaptop', 'workEnds']);
  });

  it('leaves out a part with nothing left', () => {
    const work = ['lunch', 'closeLaptop', 'workEnds'] as const;
    const day = work.map((k) => entry(k, chip[k].label));
    expect(chipGroups(day).map((g) => g.part)).toEqual(['morning', 'evening']);
  });
});

describe('chipByKey', () => {
  it('carries the spec defaults', () => {
    expect(chipByKey('alarmRings')).toMatchObject({
      label: chip.alarmRings.label,
      location: chip.alarmRings.location,
      kind: 'event',
    });
    expect(chipByKey('leaveHome')).toMatchObject({ schedule: { kind: 'weekdays' }, kind: 'action' });
    expect(chipByKey('workEnds')).toMatchObject({ schedule: { kind: 'weekdays' }, kind: 'event' });
    expect(chipByKey('lunch')).toMatchObject({
      label: chip.lunch.label,
      location: undefined,
      schedule: { kind: 'daily' },
    });
    expect(chipByKey('nope')).toBeUndefined();
  });
});
