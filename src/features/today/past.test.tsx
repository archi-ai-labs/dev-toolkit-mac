import { describe, expect, it } from 'vitest';
import type { ScorecardEntry, TimelineItem } from '../../domain/types';
import { pastItems } from './past';

const entry = (timeMin: number | undefined): TimelineItem =>
  ({ kind: 'entry', entry: { timeMin } as ScorecardEntry, scheduledToday: true, prepLines: [], gapBeforePx: 0 }) as TimelineItem;
const DAY_START = 4 * 60;

describe('pastItems', () => {
  it('counts the items above the now line', () => {
    const items = [entry(390), entry(420), { kind: 'now', nowMin: 450 } as TimelineItem, entry(480)];
    expect(pastItems(items, 450, DAY_START)).toBe(2);
  });

  it('is the whole day once its last timed entry has gone by, past midnight too', () => {
    const items = [entry(390), entry(1380), entry(undefined)];
    expect(pastItems(items, 1390, DAY_START)).toBe(3);
    expect(pastItems(items, 60, DAY_START)).toBe(3);
  });

  it('is nothing before the first entry of the day', () => {
    expect(pastItems([entry(390), entry(1380)], 300, DAY_START)).toBe(0);
  });
});
