import { act, renderHook } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import { appData, byId, done, habit, identity, keyed } from '../domain/__fixtures__/builders';
import { runsInOrder } from '../domain/scorecardRuns';
import { makeDemoData } from '../domain/seed';
import type { AppData, CheckIn, DateKey, TimelineItem } from '../domain/types';
import { setFixedNow } from '../platform/clock';
import { useAppStore } from './appStore';
import {
  useCheckInFeel,
  useHabitStatsOf,
  useReflectHistory,
  useReviewOffer,
  useRunDiff,
  useTimeline,
  useWeekSummary,
} from './selectors';

// The v1.2 selectors (SPEC §14.2, §14.4): thin wrappers over the domain, read with the pinned clock.

const H18 = 18 * 60;

/** The demo as it is built on `today`, loaded with the clock at 07:40 that day. */
function demoOn(today: DateKey): AppData {
  const [y, m, d] = today.split('-').map(Number) as [number, number, number];
  const now = new Date(y, m - 1, d, 7, 40);
  setFixedNow(now);
  let k = 0;
  const data = makeDemoData(today, () => `id${++k}`, now.toISOString());
  useAppStore.setState({ status: 'ready', profile: 'demo', data, undo: null });
  return data;
}

afterEach(() => setFixedNow(null));

describe('useReviewOffer', () => {
  it('gives the review week, and whether today is its Sunday, while the offer is due', () => {
    demoOn('2026-10-25');
    expect(renderHook(() => useReviewOffer(H18)).result.current).toEqual({ week: '2026-10-19', sunday: true });
    expect(renderHook(() => useReviewOffer(10 * 60)).result.current).toBeNull();

    demoOn('2026-10-26');
    expect(renderHook(() => useReviewOffer(8 * 60)).result.current).toEqual({ week: '2026-10-19', sunday: false });

    demoOn('2026-10-22');
    expect(renderHook(() => useReviewOffer(H18)).result.current).toBeNull();
  });
});

describe('useWeekSummary and useReflectHistory', () => {
  it('summarise the review week and list the saved weeks and runs, newest first', () => {
    const data = demoOn('2026-10-26');
    const summary = renderHook(() => useWeekSummary('2026-10-19')).result.current;
    expect(summary).toMatchObject({ week: '2026-10-19', from: '2026-10-19', to: '2026-10-25', includesToday: false });
    expect(summary.lastNext).toBe(data.weeklyReviews['2026-10-12']?.next);
    const history = renderHook(() => useReflectHistory()).result.current;
    expect(history.map((h) => h.kind)).toEqual(['week', 'run']);
  });
});

describe('useRunDiff', () => {
  it('gives the run, the one before it and their diff; undefined for an unknown id', () => {
    const data = demoOn('2026-10-22');
    const [baseline, rerun] = runsInOrder(data);
    if (!baseline || !rerun) throw new Error('the demo has two runs');
    const view = renderHook(() => useRunDiff(rerun.id)).result.current;
    expect(view?.run).toBe(rerun);
    expect(view?.previous).toBe(baseline);
    expect(view?.diff.first).toBe(false);

    const first = renderHook(() => useRunDiff(baseline.id)).result.current;
    expect(first?.previous).toBeUndefined();
    expect(first).not.toHaveProperty('previous');
    expect(first?.diff.first).toBe(true);

    expect(renderHook(() => useRunDiff('nope')).result.current).toBeUndefined();
  });
});

describe('useTimeline', () => {
  it('keeps the habit stats over a minute tick and works them out again on the next day', () => {
    demoOn('2026-10-22');
    const { result } = renderHook(() => ({ items: useTimeline(), statsOf: useHabitStatsOf() }));
    const stats = (items: TimelineItem[]) => items.flatMap((it) => (it.kind === 'habit' ? [it.stats] : []));
    const before = result.current;
    expect(stats(before.items).length).toBeGreaterThan(0);

    act(() => setFixedNow(new Date(2026, 9, 22, 7, 41)));
    const tick = result.current;
    expect(tick.items).not.toBe(before.items);
    expect(tick.statsOf).toBe(before.statsOf);
    stats(before.items).forEach((s, i) => expect(stats(tick.items)[i]).toBe(s));

    act(() => setFixedNow(new Date(2026, 9, 23, 7, 41)));
    expect(result.current.statsOf).not.toBe(before.statsOf);
  });
});

describe('useCheckInFeel', () => {
  it('follows the check-in: done, and its feel', () => {
    setFixedNow(new Date(2026, 9, 22, 7, 40));
    const base = done('h1', '2026-10-22');
    useAppStore.setState({
      status: 'ready',
      data: appData({ identities: byId(identity('i1')), habits: byId(habit('h1')), checkIns: keyed(base) }),
    });
    const target = { habitId: 'h1', date: '2026-10-22' };
    const { result } = renderHook(() => useCheckInFeel(target));
    expect(result.current).toEqual({ done: true });

    act(() => {
      const data = useAppStore.getState().data;
      const rated: CheckIn = { ...base, feel: 'heavy' } as CheckIn;
      useAppStore.setState({ data: { ...data, checkIns: keyed(rated) } });
    });
    expect(result.current).toEqual({ done: true, feel: 'heavy' });

    act(() => {
      useAppStore.setState({ data: { ...useAppStore.getState().data, checkIns: {} } });
    });
    expect(result.current).toEqual({ done: false });
    expect(renderHook(() => useCheckInFeel(undefined)).result.current).toEqual({ done: false });
  });
});
