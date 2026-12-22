import { describe, expect, it } from 'vitest';
import { appData, byId, done, entry, habit, keyed, missed, skipped } from '../../domain/__fixtures__/builders';
import { habitStatsFor } from '../../domain/rhythm';
import { buildTimeline } from '../../domain/timeline';
import type { AppData } from '../../domain/types';
import { homeDay, lastSeven, spread } from './homeDay';

const TODAY = '2026-10-22'; // a Thursday
const NOW = 10 * 60;

function dayOf(data: AppData, nowMin = NOW) {
  const stats = habitStatsFor(data, TODAY);
  const items = buildTimeline(data, TODAY, nowMin, { expandedRuns: new Set(), stats });
  return homeDay(items, TODAY, nowMin, data.settings.dayStartMin);
}
const ids = (list: readonly { habit: { id: string } }[]) => list.map((h) => h.habit.id);

const base = (over: Partial<AppData> = {}) =>
  appData({
    entries: byId(
      entry('wake', { role: 'wake', timeMin: 390, order: 1000 }),
      entry('e1', { timeMin: 420, order: 2000 }),
      entry('sleep', { role: 'sleep', timeMin: 1410, order: 1_000_000 }),
    ),
    ...over,
  });

describe('homeDay', () => {
  it('groups by what is left to do, each group by the clock', () => {
    const data = base({
      habits: byId(
        habit('evening', { timeMin: 19 * 60 }),
        habit('noon', { timeMin: 12 * 60, stackOrder: 2 }),
        habit('eight', { timeMin: 8 * 60, stackOrder: 3 }),
        habit('seven', { timeMin: 7 * 60, stackOrder: 4 }),
        habit('ticked', { timeMin: 6 * 60 + 40, stackOrder: 5 }),
        habit('weekend', { stackOrder: 6, schedules: [{ from: '2026-10-01', value: { kind: 'weekends' } }] }),
        habit('resting', { stackOrder: 7 }),
      ),
      checkIns: keyed(done('ticked', TODAY), skipped('resting', TODAY)),
    });
    const d = dayOf(data);
    expect(ids(d.late)).toEqual(['seven', 'eight']);
    expect(ids(d.upcoming)).toEqual(['noon', 'evening']);
    expect(ids(d.done)).toEqual(['ticked']);
    expect(ids(d.off).sort()).toEqual(['resting', 'weekend']);
    expect(d.next).toBe('noon');
  });

  it('takes the hour of what it comes after when it has none, and is late only once that has gone by', () => {
    const data = base({ habits: byId(habit('h1')) });
    expect(ids(dayOf(data, 420).upcoming)).toEqual(['h1']);
    expect(ids(dayOf(data, 421).late)).toEqual(['h1']);
  });

  it('after midnight, before the day turns over, the evening is late and not ahead', () => {
    const data = base({ habits: byId(habit('h1', { timeMin: 22 * 60 })) });
    data.settings = { ...data.settings, dayStartMin: 180 };
    expect(ids(dayOf(data, 60).late)).toEqual(['h1']);
  });

  it('keeps every habit that is not given up', () => {
    const data = base({ habits: byId(habit('a'), habit('b', { anchor: { type: 'entry', id: 'gone' } }), habit('c', { lifecycle: 'retired' })) });
    const d = dayOf(data);
    expect([...ids(d.late), ...ids(d.upcoming), ...ids(d.off)].sort()).toEqual(['a', 'b']);
  });
});

describe('lastSeven', () => {
  it('ends today and says each day apart: done, missed, rested, not logged, not due', () => {
    const data = base({
      habits: byId(habit('h1', { startDate: '2026-10-17' })),
      checkIns: keyed(done('h1', '2026-10-17'), missed('h1', '2026-10-18'), skipped('h1', '2026-10-19')),
    });
    data.settings = { ...data.settings, backfillDays: 1 };
    const h = dayOf(data).late[0]!;
    const week = lastSeven(data, h, TODAY);
    expect(week.map((d) => d.mark)).toEqual(['off', 'done', 'missed', 'rest', 'missed', 'open', 'today']);
    expect(week.at(-1)?.date).toBe(TODAY);
  });
});

describe('spread', () => {
  it('leaves marks that fit where they are', () => {
    expect(spread([40, 200, 772], 50, 40, 772)).toEqual([40, 200, 772]);
  });
  it('opens each crowd round its own middle and leaves the others', () => {
    expect(spread([300, 310, 600], 50, 40, 772)).toEqual([280, 330, 600]);
  });
  it('moves crowded ones apart, inside the line', () => {
    expect(spread([100, 101, 102], 50, 40, 772)).toEqual([51, 101, 151]);
    expect(spread([770, 771, 772], 50, 40, 772)).toEqual([672, 722, 772]);
  });
});
