import { describe, expect, it } from 'vitest';
import { byId, entry } from './__fixtures__/builders';
import {
  SLEEP_ORDER,
  WAKE_ORDER,
  afterSleep,
  beforeWake,
  gapPx,
  insertAfter,
  orderBetween,
  outOfOrder,
  placeByTime,
  ratingCounts,
  rebalance,
  sleepEntry,
  sortedEntries,
  timeInversions,
  wakeEntry,
  type Entries,
} from './scorecard';
import type { ScorecardEntry } from './types';

const hm = (h: number, m = 0) => h * 60 + m;
const ids = (es: Entries) => sortedEntries(es).map((e) => e.id);

const wake = entry('wake', { role: 'wake', label: 'Thức dậy', timeMin: hm(6, 30), order: WAKE_ORDER });
const sleep = entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: hm(23), order: SLEEP_ORDER });

/** wake 06:30, brush 06:45, coffee (no time), work 08:15, sleep 23:00. */
function day(...extra: ScorecardEntry[]): Entries {
  return byId(
    wake,
    entry('brush', { timeMin: hm(6, 45), order: 2000 }),
    entry('coffee', { order: 3000 }),
    entry('work', { timeMin: hm(8, 15), order: 4000 }),
    sleep,
    ...extra,
  );
}

describe('sortedEntries and bookends', () => {
  it('orders by order and leaves archived entries out', () => {
    const es = day(entry('gone', { order: 2500, archivedAt: '2026-10-01T00:00:00.000Z' }));
    expect(ids(es)).toEqual(['wake', 'brush', 'coffee', 'work', 'sleep']);
    expect(wakeEntry(es)?.id).toBe('wake');
    expect(sleepEntry(es)?.id).toBe('sleep');
    expect(wakeEntry({})).toBeUndefined();
  });
});

describe('orderBetween', () => {
  it('takes the midpoint, or steps 1000 past an open end', () => {
    expect(orderBetween(1000, 2000)).toBe(1500);
    expect(orderBetween(1000, 1001)).toBe(1000.5);
    expect(orderBetween(undefined, 2000)).toBe(1000);
    expect(orderBetween(3000, undefined)).toBe(4000);
    expect(orderBetween(undefined, undefined)).toBe(WAKE_ORDER);
  });
});

describe('rebalance', () => {
  it('reassigns 1000 * (i + 1) in sequence and leaves archived entries alone', () => {
    const es = day(entry('gone', { order: 2500, archivedAt: '2026-10-01T00:00:00.000Z' }));
    const out = rebalance(es);
    expect(sortedEntries(out).map((e) => e.order)).toEqual([1000, 2000, 3000, 4000, 5000]);
    expect(out.gone?.order).toBe(2500);
    expect(es.sleep?.order).toBe(SLEEP_ORDER); // input untouched
  });
});

describe('insertAfter', () => {
  it('inserts at the midpoint after the given entry', () => {
    const es = day();
    expect(insertAfter(es, 'brush')).toEqual({ order: 2500, entries: es });
  });

  it('defaults to after the last entry before sleep', () => {
    expect(insertAfter(day()).order).toBe((4000 + SLEEP_ORDER) / 2);
    expect(insertAfter(day(), 'nope').order).toBe((4000 + SLEEP_ORDER) / 2);
  });

  it('never passes the sleep bookend, even when asked to insert after it', () => {
    const es = day();
    const { order } = insertAfter(es, 'sleep');
    expect(order).toBeGreaterThan(4000);
    expect(order).toBeLessThan(SLEEP_ORDER);
  });

  it('keeps 40 consecutive inserts before sleep, rebalancing when the gap runs out', () => {
    let es = day();
    let last = 'work';
    for (let i = 0; i < 40; i++) {
      const r = insertAfter(es, last);
      const id = `n${i}`;
      es = { ...r.entries, [id]: entry(id, { order: r.order }) };
      last = id;
    }
    const seq = ids(es);
    expect(seq[0]).toBe('wake');
    expect(seq.at(-1)).toBe('sleep');
    expect(seq.slice(4, 44)).toEqual(Array.from({ length: 40 }, (_, i) => `n${i}`));
  });

  it('rebalances when the gap would drop below 1', () => {
    const es = byId(wake, entry('a', { order: 1000.5 }), entry('b', { order: 1001 }), sleep);
    const r = insertAfter(es, 'a');
    expect(r.entries).not.toBe(es);
    expect(r.order).toBe(2500); // a -> 2000, b -> 3000
    expect(r.entries.a?.order).toBe(2000);
  });

  it('handles an empty day and a day with only the sleep bookend', () => {
    expect(insertAfter({}).order).toBe(WAKE_ORDER);
    expect(insertAfter(byId(sleep)).order).toBe(SLEEP_ORDER - 1000);
  });
});

describe('placeByTime', () => {
  it('moves an entry up to where its time belongs', () => {
    const es = day(entry('breakfast', { timeMin: hm(7, 30), order: 5000 }));
    expect(ids(es)).toEqual(['wake', 'brush', 'coffee', 'work', 'breakfast', 'sleep']);
    const out = placeByTime(es, 'breakfast', 240);
    expect(ids(out)).toEqual(['wake', 'brush', 'coffee', 'breakfast', 'work', 'sleep']);
    expect(es.breakfast?.order).toBe(5000);
  });

  it('moves an entry down past earlier times, keeping untimed entries in their order', () => {
    const es = day(entry('meet', { timeMin: hm(9), order: 1500 }));
    const out = placeByTime(es, 'meet', 240);
    expect(ids(out)).toEqual(['wake', 'brush', 'coffee', 'work', 'meet', 'sleep']);
  });

  it('is a no-op when the entry already sits between its timed neighbours', () => {
    const es = day(entry('tea', { timeMin: hm(7), order: 2500 }));
    expect(placeByTime(es, 'tea', 240)).toBe(es);
  });

  it('places 00:30 after 23:00 when the day starts at 04:00, still before the sleep bookend', () => {
    const es = byId(
      wake,
      entry('late', { timeMin: hm(0, 30), order: 2000 }),
      entry('bed', { timeMin: hm(23), order: 3000 }),
      { ...sleep, timeMin: hm(23, 30) },
    );
    expect(ids(placeByTime(es, 'late', 240))).toEqual(['wake', 'bed', 'late', 'sleep']);
    // With a midnight day start, 00:30 is the earliest time of the day.
    expect(ids(placeByTime(es, 'late', 0))).toEqual(['wake', 'late', 'bed', 'sleep']);
  });

  it('never moves bookends, untimed or archived entries', () => {
    const es = day();
    expect(placeByTime({ ...es, wake: { ...wake, timeMin: hm(23, 50) } }, 'wake', 240).wake?.order).toBe(WAKE_ORDER);
    expect(placeByTime(es, 'sleep', 240)).toBe(es);
    expect(placeByTime(es, 'coffee', 240)).toBe(es);
    expect(placeByTime(es, 'missing', 240)).toBe(es);
  });

  it('does not pass the wake bookend for a time before waking', () => {
    const es = day(entry('early', { timeMin: hm(5), order: 3500 }));
    expect(ids(placeByTime(es, 'early', 240))).toEqual(['wake', 'early', 'brush', 'coffee', 'work', 'sleep']);
  });

  it('rebalances when the target slot has no room', () => {
    const es = byId(
      wake,
      entry('a', { timeMin: hm(7), order: 1000.25 }),
      entry('b', { timeMin: hm(8), order: 1000.75 }),
      entry('x', { timeMin: hm(7, 30), order: 5000 }),
      sleep,
    );
    const out = placeByTime(es, 'x', 240);
    expect(ids(out)).toEqual(['wake', 'a', 'x', 'b', 'sleep']);
    expect(sortedEntries(out).map((e) => e.order)).toEqual([1000, 2000, 3000, 4000, 5000]);
  });
});

describe('beforeWake', () => {
  it('reports the wake bookend for a timed entry earlier than it', () => {
    // "5h45 tắt báo thức" on a fresh day lands right after "06:30 Thức dậy".
    const es = day(entry('alarm', { timeMin: hm(5, 45), order: 1500 }));
    expect(beforeWake(es, 'alarm', 240)).toEqual({ wakeId: 'wake', wakeMin: hm(6, 30) });
    // Wherever it sits in the list.
    const later = day(entry('alarm', { timeMin: hm(5, 45), order: 9000 }));
    expect(beforeWake(later, 'alarm', 240)).toEqual({ wakeId: 'wake', wakeMin: hm(6, 30) });
  });

  it('is null at or after the wake time, for bookends, untimed or unknown entries, or an untimed wake', () => {
    expect(beforeWake(day(entry('same', { timeMin: hm(6, 30), order: 1500 })), 'same', 240)).toBeNull();
    expect(beforeWake(day(), 'brush', 240)).toBeNull();
    expect(beforeWake(day(), 'coffee', 240)).toBeNull();
    expect(beforeWake(day(), 'wake', 240)).toBeNull();
    expect(beforeWake(day(), 'nope', 240)).toBeNull();
    const noWakeTime = { ...day(entry('alarm', { timeMin: hm(5), order: 1500 })), wake: { ...wake, timeMin: undefined } };
    expect(beforeWake(noWakeTime, 'alarm', 240)).toBeNull();
  });

  it('uses the logical day: 01:00 after a 04:00 day start is late at night, not before waking', () => {
    const es = day(entry('late', { timeMin: hm(1), order: 9000 }));
    expect(beforeWake(es, 'late', 240)).toBeNull();
    expect(beforeWake(es, 'late', 0)).toEqual({ wakeId: 'wake', wakeMin: hm(6, 30) });
  });
});

describe('afterSleep', () => {
  it('reports the sleep bookend for a timed entry later than it, past midnight included', () => {
    const es = day(entry('lights', { timeMin: hm(23, 30), order: 9000 }), entry('story', { timeMin: hm(0, 30), order: 9500 }));
    expect(afterSleep(es, 'lights', 240)).toEqual({ sleepId: 'sleep', sleepMin: hm(23) });
    // 00:30 is the same night with a 04:00 day start.
    expect(afterSleep(es, 'story', 240)).toEqual({ sleepId: 'sleep', sleepMin: hm(23) });
  });

  it('is null at or before the sleep time, for bookends, untimed or unknown entries, or an untimed bookend', () => {
    expect(afterSleep(day(entry('bed', { timeMin: hm(22, 30), order: 9000 })), 'bed', 240)).toBeNull();
    expect(afterSleep(day(entry('same', { timeMin: hm(23), order: 9000 })), 'same', 240)).toBeNull();
    expect(afterSleep(day(), 'coffee', 240)).toBeNull();
    expect(afterSleep(day(), 'sleep', 240)).toBeNull();
    expect(afterSleep(day(), 'wake', 240)).toBeNull();
    expect(afterSleep(day(), 'nope', 240)).toBeNull();
    const late = entry('lights', { timeMin: hm(23, 30), order: 9000 });
    expect(afterSleep({ ...day(late), sleep: { ...sleep, timeMin: undefined } }, 'lights', 240)).toBeNull();
    expect(afterSleep({ ...day(late), wake: { ...wake, timeMin: undefined } }, 'lights', 240)).toBeNull();
  });

  it('has nothing to report when bed time comes before waking up in the logical day', () => {
    // A night shift: up at 14:00, to bed at 05:00.
    const es = byId(
      { ...wake, timeMin: hm(14) },
      entry('work', { timeMin: hm(22), order: 2000 }),
      entry('home', { timeMin: hm(4, 30), order: 3000 }),
      { ...sleep, timeMin: hm(5) },
    );
    expect(afterSleep(es, 'work', 240)).toBeNull();
    expect(afterSleep(es, 'home', 240)).toBeNull();
  });
});

describe('outOfOrder', () => {
  it('reports the nearest timed entry above when it is later', () => {
    const es = day(entry('breakfast', { timeMin: hm(7, 30), order: 5000 }));
    expect(outOfOrder(es, 'breakfast', 240)).toEqual({ above: 'work' });
  });

  it('skips untimed entries and returns null when in order', () => {
    const es = day(entry('tea', { timeMin: hm(7), order: 3500 }));
    expect(outOfOrder(es, 'tea', 240)).toBeNull();
    expect(outOfOrder(day(entry('late', { timeMin: hm(9), order: 5000 })), 'late', 240)).toBeNull();
  });

  it('uses the logical day: 00:30 after 23:00 is in order with a 04:00 start', () => {
    const es = byId(wake, entry('bed', { timeMin: hm(23), order: 2000 }), entry('late', { timeMin: hm(0, 30), order: 3000 }), sleep);
    expect(outOfOrder(es, 'late', 240)).toBeNull();
    expect(outOfOrder(es, 'late', 0)).toEqual({ above: 'bed' });
  });

  it('never reports the wake bookend, and ignores bookends and untimed targets', () => {
    const es = day(entry('early', { timeMin: hm(6), order: 1500 }));
    expect(outOfOrder(es, 'early', 240)).toBeNull();
    expect(outOfOrder(es, 'coffee', 240)).toBeNull();
    expect(outOfOrder({ ...es, sleep: { ...sleep, timeMin: hm(5) } }, 'sleep', 240)).toBeNull();
  });
});

describe('timeInversions', () => {
  it('lists timed entries earlier than a timed entry before them', () => {
    const es = day(entry('x', { timeMin: hm(7), order: 4500 }), entry('y', { timeMin: hm(8), order: 4600 }));
    expect(timeInversions(es, 240)).toEqual(['x', 'y']);
    expect(timeInversions(day(), 240)).toEqual([]);
  });
});

describe('ratingCounts', () => {
  it('counts every active entry, bookends included', () => {
    const es = byId(
      { ...wake, rating: '=' },
      entry('a', { rating: '+' }),
      entry('b', { rating: '+' }),
      entry('c', { rating: '-' }),
      entry('d', { rating: null }),
      entry('gone', { rating: '+', archivedAt: '2026-10-01T00:00:00.000Z' }),
      { ...sleep, rating: '-' },
    );
    expect(ratingCounts(es)).toEqual({ plus: 2, minus: 2, neutral: 1, unrated: 1 });
  });
});

describe('gapPx', () => {
  it('grows with the square root and caps at 40', () => {
    expect(gapPx(0)).toBe(0);
    expect(gapPx(25)).toBe(20);
    expect(gapPx(200)).toBe(40);
    expect(gapPx(-30)).toBe(0);
    expect(gapPx(10)).toBe(13);
  });
});
