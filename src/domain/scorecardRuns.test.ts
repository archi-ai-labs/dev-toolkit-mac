import { describe, expect, it } from 'vitest';
import {
  RERUN_DUE_DAYS,
  latestRun,
  matchRuns,
  previousRun,
  rerunDue,
  runCounts,
  runsInOrder,
  scorecardDiff,
  snapshotEntries,
} from './scorecardRuns';
import { TODAY, back, makeData, makeEntry, makeHabit, makePlan, sleep, wake } from './testFactories';
import type { AppData, DateKey, Rating, ScorecardRun, ScorecardRunEntry } from './types';

const E = (id: string, label: string, rating: Rating | null = '=', role?: 'wake' | 'sleep'): ScorecardRunEntry => ({
  id,
  label,
  rating,
  ...(role ? { role } : {}),
});

const PREV_AT = '2026-09-01T13:00:00.000Z';
const NEXT_AT = '2026-10-01T13:00:00.000Z';

const run = (id: string, at: string, entries: ScorecardRunEntry[], kind: ScorecardRun['kind'] = 'rerun', on?: DateKey): ScorecardRun => ({
  id,
  kind,
  on: on ?? at.slice(0, 10),
  at,
  entries,
});

const finished = (over: Partial<AppData> = {}): AppData => {
  const data = makeData();
  return { ...data, progress: { ...data.progress, onboardingStep: 'done' }, ...over };
};

describe('runs in order', () => {
  const a = run('a', PREV_AT, [E('e1', 'Pha cà phê')], 'baseline');
  const b = run('b', NEXT_AT, [E('e1', 'Pha cà phê')]);
  const c = run('c', NEXT_AT, [E('e1', 'Pha cà phê')]);
  const data = finished({ scorecardRuns: { c, b, a } });

  it('sorts by at, then id', () => {
    expect(runsInOrder(data).map((r) => r.id)).toEqual(['a', 'b', 'c']);
    expect(latestRun(data)?.id).toBe('c');
    expect(latestRun(finished())).toBeUndefined();
  });

  it('finds the run before, never for the first or an unknown id', () => {
    expect(previousRun(data, 'c')?.id).toBe('b');
    expect(previousRun(data, 'b')?.id).toBe('a');
    expect(previousRun(data, 'a')).toBeUndefined();
    expect(previousRun(data, 'zz')).toBeUndefined();
  });
});

describe('snapshotEntries and runCounts', () => {
  it('snapshots non-archived entries in day order, bookends included, with role only on bookends', () => {
    const data = makeData({
      entries: [
        sleep({ rating: '-' }),
        makeEntry({ id: 'b', label: 'Ăn tối', order: 3000, rating: '+', ratingNote: 'ấm áp', timeMin: 1140 }),
        makeEntry({ id: 'gone', label: 'Đọc báo', order: 2500, archivedAt: '2026-10-01T00:00:00.000Z' }),
        makeEntry({ id: 'a', label: 'Pha cà phê', order: 2000 }),
        wake({ rating: '=' }),
      ],
    });
    expect(snapshotEntries(data)).toEqual([
      { id: 'wake', label: 'Thức dậy', rating: '=', role: 'wake' },
      { id: 'a', label: 'Pha cà phê', rating: null },
      { id: 'b', label: 'Ăn tối', rating: '+' },
      { id: 'sleep', label: 'Đi ngủ', rating: '-', role: 'sleep' },
    ]);
  });

  it('counts every rating, bookends included', () => {
    expect(runCounts([E('w', 'W', '=', 'wake'), E('a', 'A', '+'), E('b', 'B', '-'), E('c', 'C', null), E('s', 'S', '-', 'sleep')])).toEqual({
      plus: 1,
      minus: 2,
      neutral: 1,
      unrated: 1,
    });
    expect(runCounts([])).toEqual({ plus: 0, minus: 0, neutral: 0, unrated: 0 });
  });
});

describe('rerunDue', () => {
  const at = (on: DateKey) => run('r', `${on}T13:00:00.000Z`, [E('e1', 'Pha cà phê')], 'baseline', on);

  it('is due with no run, and once the latest is 28 days old', () => {
    expect(RERUN_DUE_DAYS).toBe(28);
    expect(rerunDue(finished(), TODAY)).toBe(true);
    expect(rerunDue(finished({ scorecardRuns: { r: at(back(27)) } }), TODAY)).toBe(false);
    expect(rerunDue(finished({ scorecardRuns: { r: at(back(28)) } }), TODAY)).toBe(true);
  });

  it('is never due before onboarding is done', () => {
    expect(rerunDue(makeData(), TODAY)).toBe(false);
  });
});

describe('matchRuns', () => {
  it('matches by id through a rename and a move', () => {
    const m = matchRuns([E('a', 'Pha cà phê'), E('b', 'Ăn sáng')], [E('b', 'Ăn sáng'), E('a', 'Pha trà')]);
    expect(m.pairs.map(([p, n]) => [p.label, n.label])).toEqual([
      ['Ăn sáng', 'Ăn sáng'],
      ['Pha cà phê', 'Pha trà'],
    ]);
    expect(m.gone).toEqual([]);
    expect(m.added).toEqual([]);
  });

  it('pairs the bookends by role whatever their ids', () => {
    const m = matchRuns([E('w1', 'Thức dậy', '=', 'wake'), E('s1', 'Đi ngủ', '-', 'sleep')], [E('w2', 'Chuông reo', '+', 'wake'), E('s2', 'Đi ngủ', '-', 'sleep')]);
    expect(m.pairs.map(([p, n]) => [p.id, n.id])).toEqual([
      ['w1', 'w2'],
      ['s1', 's2'],
    ]);
  });

  it('pairs an entry deleted and re-added by its text, first unmatched with first unmatched, in day order', () => {
    const m = matchRuns(
      [E('old1', 'Ăn tối'), E('old2', 'ăn  tối '), E('x', 'Đọc báo')],
      [E('new1', 'Ăn tối', '+'), E('y', 'Đi dạo'), E('new2', 'Ăn tối')],
    );
    expect(m.pairs.map(([p, n]) => [p.id, n.id])).toEqual([
      ['old1', 'new1'],
      ['old2', 'new2'],
    ]);
    expect(m.gone.map((e) => e.id)).toEqual(['x']);
    expect(m.added.map((e) => e.id)).toEqual(['y']);
  });

  it('prefers the id over the text, one to one', () => {
    // 'a' keeps its id; the re-added 'b' with the same text as 'a' finds nothing left to pair with.
    const m = matchRuns([E('a', 'Ăn tối')], [E('b', 'Ăn tối'), E('a', 'Ăn tối muộn')]);
    expect(m.pairs.map(([p, n]) => [p.id, n.id])).toEqual([['a', 'a']]);
    expect(m.added.map((e) => e.id)).toEqual(['b']);
  });

  it('sends leftovers to gone (prev order) and added (next order)', () => {
    const m = matchRuns([E('z', 'Z'), E('a', 'A'), E('y', 'Y')], [E('a', 'A'), E('q', 'Q'), E('p', 'P')]);
    expect(m.gone.map((e) => e.id)).toEqual(['z', 'y']);
    expect(m.added.map((e) => e.id)).toEqual(['q', 'p']);
  });
});

describe('scorecardDiff', () => {
  const prev = run(
    'r0',
    PREV_AT,
    [
      E('w', 'Thức dậy', '=', 'wake'),
      E('a', 'A', '-'),
      E('b', 'B', '+'),
      E('c', 'C', '-'),
      E('d', 'D', null),
      E('e', 'E', '+'),
      E('f', 'Pha cà phê', '='),
      E('g', 'Gone', '-'),
      E('s', 'Đi ngủ', '-', 'sleep'),
    ],
    'baseline',
  );
  const next = run('r1', NEXT_AT, [
    E('w', 'Thức dậy', '=', 'wake'),
    E('a', 'A', '+'),
    E('b', 'B', '-'),
    E('c', 'C', '='),
    E('d', 'D', '+'),
    E('e', 'E', null),
    E('f', 'Pha trà', '='),
    E('n', 'New', '='),
    E('s', 'Đi ngủ', '-', 'sleep'),
  ]);
  const data = finished();

  it('puts every rating change in one group, in next’s day order, and counts the rest as unchanged', () => {
    const diff = scorecardDiff(data, prev, next);
    expect(diff.first).toBe(false);
    expect(diff.changed.map((r) => [r.id, r.from, r.to])).toEqual([
      ['a', '-', '+'],
      ['b', '+', '-'],
      ['c', '-', '='],
      ['d', null, '+'],
      ['e', '+', null],
    ]);
    // w, f (renamed, same rating) and s.
    expect(diff.unchanged).toBe(3);
    expect(diff.added).toEqual([{ id: 'n', label: 'New', from: null, to: '=' }]);
    expect(diff.gone).toEqual([{ id: 'g', label: 'Gone', from: '-', to: null }]);
    expect(diff.after).toEqual({ plus: 2, minus: 2, neutral: 4, unrated: 1 });
  });

  it('names the old label of a renamed pair that changed rating', () => {
    const renamed = run('r1', NEXT_AT, [E('f', 'Pha trà', '+')]);
    expect(scorecardDiff(data, prev, renamed).changed).toEqual([{ id: 'f', label: 'Pha trà', previousLabel: 'Pha cà phê', from: '=', to: '+' }]);
  });

  it.each([
    ['case only', 'Ăn tối', 'ăn tối'],
    ['a double inner space', 'Ăn  tối', 'Ăn tối'],
    ['NFD against NFC', 'Ăn tối'.normalize('NFD'), 'Ăn tối'],
  ])('is no rename when the labels differ by %s, whether paired by text or by id', (_k, before, after) => {
    const byText = scorecardDiff(data, run('r0', PREV_AT, [E('x', before, '=')]), run('r1', NEXT_AT, [E('y', after, '+')]));
    expect(byText.changed).toEqual([{ id: 'y', label: after, from: '=', to: '+' }]);
    const byId = scorecardDiff(data, run('r0', PREV_AT, [E('x', before, '=')]), run('r1', NEXT_AT, [E('x', after, '+')]));
    expect(byId.changed[0]).not.toHaveProperty('previousLabel');
  });

  it('with no previous run fills only after (the first run)', () => {
    expect(scorecardDiff(data, undefined, prev)).toEqual({
      first: true,
      changed: [],
      added: [],
      gone: [],
      unchanged: 0,
      after: { plus: 2, minus: 4, neutral: 2, unrated: 1 },
      habitsAdded: [],
      habitsRetired: [],
      plansStarted: [],
    });
  });

  it('marks a row whose entry had a live or an ended plan at next.at', () => {
    const plans = [
      // Live at next.at (ended later).
      makePlan({ id: 'pa', entryId: 'a', createdAt: '2026-09-10T00:00:00.000Z', status: 'ended', endedAt: '2026-10-05T00:00:00.000Z' }),
      // Ended exactly at next.at.
      makePlan({ id: 'pb', entryId: 'b', createdAt: '2026-09-10T00:00:00.000Z', status: 'ended', endedAt: NEXT_AT }),
      // Created after next.at: not yet a plan then.
      makePlan({ id: 'pc', entryId: 'c', createdAt: '2026-10-02T00:00:00.000Z' }),
      // Active.
      makePlan({ id: 'pg', entryId: 'g', createdAt: '2026-08-01T00:00:00.000Z' }),
    ];
    const withPlans = finished({ breakPlans: Object.fromEntries(plans.map((p) => [p.id, p])) });
    const diff = scorecardDiff(withPlans, prev, next);
    const planOf = (id: string) => [...diff.changed, ...diff.gone].find((r) => r.id === id)?.plan;
    expect(planOf('a')).toBe('live');
    expect(planOf('b')).toBe('ended');
    expect(planOf('c')).toBeUndefined();
    expect(planOf('g')).toBe('live');
  });

  it('lists habits built in (prev.at, next.at], without one retired by then, by their text on next.on', () => {
    const h = (id: string, createdAt: string, over = {}) =>
      makeHabit({ id, createdAt, startDate: '2026-08-01', twoMinute: `${id} 2 phút`, ...over });
    const habits = [
      h('atPrev', PREV_AT),
      h('atNext', NEXT_AT, {
        levels: [
          { from: '2026-08-01', text: 'Đọc 5 trang', reason: 'start' },
          { from: '2026-10-20', text: 'Đọc 10 trang', reason: 'upgrade' },
        ],
      }),
      h('after', '2026-10-01T13:00:01.000Z'),
      h('inBetween', '2026-09-15T00:00:00.000Z', { lifecycle: 'retired', retiredAt: '2026-09-20T00:00:00.000Z' }),
      h('retiredLater', '2026-09-15T00:00:00.000Z', { lifecycle: 'retired', retiredAt: '2026-10-10T00:00:00.000Z' }),
      h('old', '2026-08-01T00:00:00.000Z', { lifecycle: 'retired', retiredAt: '2026-09-25T00:00:00.000Z' }),
      h('oldAtNext', '2026-08-01T00:00:00.000Z', { lifecycle: 'retired', retiredAt: NEXT_AT }),
      h('oldAtPrev', '2026-08-01T00:00:00.000Z', { lifecycle: 'retired', retiredAt: PREV_AT }),
    ];
    const diff = scorecardDiff(finished({ habits: Object.fromEntries(habits.map((x) => [x.id, x])) }), prev, next);
    expect(diff.habitsAdded).toEqual([
      { id: 'retiredLater', text: 'retiredLater 2 phút' },
      { id: 'atNext', text: 'Đọc 5 trang' },
    ]);
    expect(diff.habitsRetired.map((x) => x.id).sort()).toEqual(['inBetween', 'old', 'oldAtNext']);
  });

  it('lists plans started in between, labelled from the next snapshot or else the live entry', () => {
    const plans = [
      makePlan({ id: 'p1', entryId: 'a', createdAt: '2026-09-10T00:00:00.000Z' }),
      makePlan({ id: 'p2', entryId: 'minus', createdAt: '2026-09-12T00:00:00.000Z', status: 'ended' }),
      makePlan({ id: 'p0', entryId: 'b', createdAt: PREV_AT }),
    ];
    const withPlans = makeData({
      entries: [wake(), makeEntry({ id: 'minus', label: 'Lướt mạng', order: 2000, rating: '-' }), sleep()],
      plans,
    });
    expect(scorecardDiff(withPlans, prev, next).plansStarted).toEqual([
      { id: 'p1', label: 'A' },
      { id: 'p2', label: 'Lướt mạng' },
    ]);
  });

  it('says nothing changed for two equal runs', () => {
    const diff = scorecardDiff(data, prev, run('r1', NEXT_AT, prev.entries));
    expect(diff).toMatchObject({ changed: [], added: [], gone: [], unchanged: prev.entries.length });
  });
});
