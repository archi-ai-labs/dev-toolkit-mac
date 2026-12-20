import { describe, expect, it } from 'vitest';
import { vi as copy } from '../../copy/vi';
import { dayRel } from '../../domain/time';
import type { ScorecardEntry } from '../../domain/types';
import { SAMPLE_KEYS, sampleDayInputs } from './sampleDays';

const at = (h: number, m = 0) => h * 60 + m;
const START = 240;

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
    createdAt: '2026-10-28T00:00:00.000Z',
    updatedAt: '2026-10-28T00:00:00.000Z',
  };
}

const day = (wake: number | undefined, sleep: number | undefined, ...own: ScorecardEntry[]) => [
  entry('wake', 'Thức dậy', wake, 'wake'),
  ...own,
  entry('sleep', 'Đi ngủ', sleep, 'sleep'),
];

let n = 0;
const ids = () => `n${++n}`;

describe('sampleDayInputs', () => {
  it('fills an empty day in order, every time between waking up and bed and running forward', () => {
    for (const key of SAMPLE_KEYS) {
      const inputs = sampleDayInputs(key, day(at(6), at(23)), START, ids);
      expect(inputs.length).toBeGreaterThanOrEqual(14);
      expect(inputs[0]?.afterId).toBe('wake');
      inputs.slice(1).forEach((input, i) => expect(input.afterId).toBe(inputs[i]?.id));
      const times = inputs.flatMap((input) => (input.timeMin === undefined ? [] : [dayRel(input.timeMin, START)]));
      times.forEach((t, i) => {
        expect(t).toBeGreaterThan(i === 0 ? dayRel(at(6), START) : (times[i - 1] ?? 0));
        expect(t).toBeLessThan(dayRel(at(23), START));
      });
    }
  });

  it('times the morning from waking up and the evening from bed', () => {
    const inputs = sampleDayInputs('office', day(at(6, 30), at(22, 30)), START, ids);
    const time = (label: string) => inputs.find((i) => i.label === label)?.timeMin;
    expect(time(copy.onboarding.chips.alarmOff.label)).toBe(at(6, 35));
    expect(time(copy.onboarding.chips.lunch.label)).toBe(at(12));
    expect(time(copy.onboarding.chips.intoBed.label)).toBe(at(22, 15));
  });

  it('pushes a usual hour past a late morning, and drops the time of one that would reach bed', () => {
    const inputs = sampleDayInputs('office', day(at(8), at(20)), START, ids);
    const time = (label: string) => inputs.find((i) => i.label === label)?.timeMin;
    // Leaving at 09:15 (an hour and a quarter after waking up) puts the laptop after it, not at 08:30.
    expect(time(copy.onboarding.chips.leaveHome.label)).toBe(at(9, 15));
    expect(time(copy.onboarding.chips.openLaptop.label)).toBe(at(9, 20));
    // Dinner at 19:15 still fits before 20:00; nothing is timed at or after bed.
    expect(inputs.every((i) => i.timeMin === undefined || i.timeMin < at(20))).toBe(true);
  });

  it('keeps what the user told and fits the sample around it by time', () => {
    const own = [entry('teeth', 'đánh răng'), entry('gym', 'Đi tập', at(18))];
    const inputs = sampleDayInputs('office', day(at(6), at(23), ...own), START, ids);
    const labels = inputs.map((i) => i.label);
    expect(labels).not.toContain(copy.onboarding.chips.brushTeeth.label);
    // "Đi tập" at 18:00 sits between going home (18:15 in the sample) and what comes before it.
    const home = inputs.find((i) => i.label === copy.onboarding.chips.arriveHome.label);
    expect(home?.afterId).toBe('gym');
  });

  it('adds nothing before both bookends have a time', () => {
    expect(sampleDayInputs('student', day(at(6), undefined), START, ids)).toEqual([]);
  });
});
