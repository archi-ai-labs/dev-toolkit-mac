import { describe, expect, it } from 'vitest';
import {
  anchorCandidates,
  anchorEnd,
  anchorEnds,
  anchorKindOf,
  anchorLabel,
  anchorLocation,
  anchorScheduleOn,
  assertAnchorTarget,
  chainRoot,
  childrenOf,
  dayStacks,
  effectiveTime,
  issuesFor,
  rankFirstHabitAnchors,
  sameRef,
  spreadFirstHabitAnchors,
  stackChain,
  stackTail,
  suggestReanchor,
  wouldCycle,
  type DayStack,
} from './anchors';
import { isDomainError } from './errors';
import { sortedEntries } from './scorecard';
import {
  NOW_ISO,
  TODAY,
  back,
  doneRange,
  entryRef,
  habitRef,
  hm,
  makeData,
  makeDraft,
  makeEntry,
  makeHabit,
  habitIn,
  sleep,
  wake,
} from './testFactories';
import type { AnchorRef, AppData, BreakPlan, Candidate, Habit, Rating, Schedule } from './types';

const entries = () => [
  wake({ label: 'Chuông báo thức reo', kind: 'event', location: 'phòng ngủ', rating: '=' }),
  makeEntry({ id: 'e1', order: 2000, label: 'Đánh răng', timeMin: hm(6, 50), location: 'phòng tắm', rating: '+' }),
  makeEntry({ id: 'e2', order: 3000, label: 'Pha cà phê', timeMin: hm(7), durationMin: 5, location: 'bàn ăn', rating: '=' }),
  makeEntry({
    id: 'e3',
    order: 4000,
    label: 'Ăn sáng cùng gia đình',
    timeMin: hm(7, 15),
    location: 'bàn ăn',
    rating: '+',
    oftenRushed: true,
  }),
  makeEntry({ id: 'e4', order: 5000, label: 'Chạy xe đi làm', timeMin: hm(7, 45), schedule: { kind: 'weekdays' } }),
  makeEntry({ id: 'e5', order: 6000, label: 'Lướt điện thoại', timeMin: hm(8), location: 'phòng ngủ', rating: '-' }),
  makeEntry({ id: 'e6', order: 7000, label: 'Buổi tối', timeMin: hm(20) }),
  sleep({ rating: '-' }),
];

const consistent = (id: string) => doneRange(id, back(30), back(1));

/** e2 carries hA (consistent) then hC; hA carries hB (too new to anchor); hC carries hD. */
function world(): AppData {
  return makeData({
    entries: entries(),
    habits: [
      makeHabit({ id: 'hA', anchor: entryRef('e2'), stackOrder: 1, startDate: back(30), twoMinute: 'Mở sách, đọc 1 trang' }),
      makeHabit({ id: 'hB', anchor: habitRef('hA'), stackOrder: 1, startDate: back(3), twoMinute: 'Viết 1 dòng vào sổ' }),
      makeHabit({ id: 'hC', anchor: entryRef('e2'), stackOrder: 2, startDate: back(30), timeMin: hm(7, 30) }),
      makeHabit({ id: 'hD', anchor: habitRef('hC'), stackOrder: 1, startDate: back(30) }),
      makeHabit({ id: 'hP', anchor: entryRef('e1'), lifecycle: 'paused', pauses: [{ from: back(2) }], startDate: back(30) }),
      makeHabit({ id: 'hR', anchor: entryRef('e1'), lifecycle: 'retired', startDate: back(30) }),
    ],
    checkIns: [
      ...consistent('hA'),
      ...doneRange('hB', back(3), back(1)),
      ...consistent('hC'),
      ...consistent('hD'),
      ...consistent('hP'),
    ],
  });
}

const ids = (cs: Candidate[]) => cs.map((c) => c.ref.id);
const byId = (cs: Candidate[], id: string) => cs.find((c) => c.ref.id === id);
const readingDraft = makeDraft({ behavior: 'Đọc sách 20 phút', schedule: { kind: 'daily' }, location: 'bàn ăn' });

describe('refs and resolution', () => {
  it('compares refs structurally', () => {
    expect(sameRef(entryRef('a'), entryRef('a'))).toBe(true);
    expect(sameRef(entryRef('a'), habitRef('a'))).toBe(false);
    expect(sameRef(undefined, undefined)).toBe(true);
    expect(sameRef(entryRef('a'), undefined)).toBe(false);
  });

  it('resolves labels, kinds, schedules and locations for entries and habits', () => {
    const data = world();
    expect(anchorLabel(data, entryRef('e2'), TODAY)).toBe('Pha cà phê');
    expect(anchorLabel(data, habitRef('hA'), TODAY)).toBe('Mở sách, đọc 1 trang');
    expect(anchorLabel(data, habitRef('nope'), TODAY)).toBe('');
    expect(anchorKindOf(data, entryRef('wake'))).toBe('event');
    expect(anchorKindOf(data, habitRef('hA'))).toBe('habit');
    expect(anchorScheduleOn(data, entryRef('e4'), TODAY)).toEqual({ kind: 'weekdays' });
    expect(anchorScheduleOn(data, habitRef('hA'), TODAY)).toEqual({ kind: 'daily' });
    expect(anchorLocation(data, entryRef('e4'))).toBeUndefined();
    expect(anchorLocation(data, habitRef('hA'))).toBe('bàn ăn');
  });

  it('finds the chain root and the chain down to a habit', () => {
    const data = world();
    expect(chainRoot(data, habitRef('hB'))?.id).toBe('e2');
    expect(chainRoot(data, entryRef('e3'))?.id).toBe('e3');
    expect(stackChain(data, 'hB')).toEqual({ root: data.entries.e2, habits: [data.habits.hA, data.habits.hB] });
    expect(stackChain(data, 'nope')).toEqual({ habits: [] });
  });

  it('survives an anchor loop in corrupted data', () => {
    const data = makeData({
      habits: [
        makeHabit({ id: 'x', anchor: habitRef('y') }),
        makeHabit({ id: 'y', anchor: habitRef('x') }),
      ],
    });
    expect(chainRoot(data, habitRef('x'))).toBeUndefined();
    expect(effectiveTime(data, habitIn(data, 'x'))).toBeUndefined();
    expect(stackChain(data, 'x').root).toBeUndefined();
  });
});

describe('anchorEnd and effectiveTime', () => {
  it('follows the chain: entry end, then +2 per habit, unless a habit has its own time', () => {
    const data = world();
    expect(anchorEnd(data, entryRef('e2'))).toBe(hm(7, 5));
    expect(effectiveTime(data, habitIn(data, 'hA'))).toBe(hm(7, 5));
    expect(anchorEnd(data, habitRef('hA'))).toBe(hm(7, 7));
    expect(effectiveTime(data, habitIn(data, 'hB'))).toBe(hm(7, 7));
    expect(effectiveTime(data, habitIn(data, 'hC'))).toBe(hm(7, 30));
    expect(effectiveTime(data, habitIn(data, 'hD'))).toBe(hm(7, 32));
  });

  it('propagates an unknown time as undefined down the chain', () => {
    const data = makeData({
      entries: [wake(), makeEntry({ id: 'u', order: 2000 }), sleep()],
      habits: [makeHabit({ id: 'h1', anchor: entryRef('u') }), makeHabit({ id: 'h2', anchor: habitRef('h1') })],
    });
    expect(anchorEnd(data, entryRef('u'))).toBeUndefined();
    expect(effectiveTime(data, habitIn(data, 'h1'))).toBeUndefined();
    expect(effectiveTime(data, habitIn(data, 'h2'))).toBeUndefined();
    expect(anchorEnd(data, habitRef('missing'))).toBeUndefined();
  });

  it('wraps past midnight', () => {
    const data = makeData({ entries: [wake(), makeEntry({ id: 'late', order: 2000, timeMin: hm(23, 58), durationMin: 5 }), sleep()] });
    expect(anchorEnd(data, entryRef('late'))).toBe(3);
  });
});

describe('childrenOf, dayStacks and stackTail', () => {
  it('orders children by stackOrder then createdAt and hides retired habits', () => {
    const data = makeData({
      habits: [
        makeHabit({ id: 'b', stackOrder: 2, createdAt: '2026-01-01T00:00:00.000Z' }),
        makeHabit({ id: 'a2', stackOrder: 1, createdAt: '2026-02-01T00:00:00.000Z' }),
        makeHabit({ id: 'a1', stackOrder: 1, createdAt: '2026-01-15T00:00:00.000Z' }),
        makeHabit({ id: 'gone', stackOrder: 0, lifecycle: 'retired' }),
      ],
    });
    expect(childrenOf(data, entryRef('e1')).map((h) => h.id)).toEqual(['a1', 'a2', 'b']);
  });

  it('lists each entry with its stack depth-first', () => {
    const stacks = dayStacks(world());
    expect(stacks.map((s) => [s.entry.id, s.habits.map((h) => h.id)])).toEqual([
      ['wake', []],
      ['e1', ['hP']],
      ['e2', ['hA', 'hB', 'hC', 'hD']],
      ['e3', []],
      ['e4', []],
      ['e5', []],
      ['e6', []],
      ['sleep', []],
    ]);
  });

  it('stackTail is the last habit depth-first, optionally ignoring a subtree', () => {
    const data = world();
    expect(stackTail(data, entryRef('e2'))?.id).toBe('hD');
    expect(stackTail(data, habitRef('hA'))?.id).toBe('hB');
    expect(stackTail(data, entryRef('e3'))).toBeUndefined();
    expect(stackTail(data, entryRef('e2'), 'hC')?.id).toBe('hB');
    expect(stackTail(data, entryRef('e2'), 'hA')?.id).toBe('hD');
  });

  it('gives the same answers as the recursive walks on random forests with loops, retired habits and ties', () => {
    for (let seed = 1; seed <= 300; seed++) {
      const data = randomForest(seed);
      const habits = Object.values(data.habits);
      const shown = (stacks: DayStack[]) => stacks.map((s) => [s.entry.id, s.habits.map((h) => h.id)]);
      expect(shown(dayStacks(data)), `seed ${seed}`).toEqual(shown(oldDayStacks(data)));
      expect(habits.map((h) => effectiveTime(data, h)), `seed ${seed}`).toEqual(habits.map((h) => oldEffectiveTime(data, h)));

      const refs: AnchorRef[] = [
        ...Object.keys(data.entries).map(entryRef),
        ...habits.map((h) => habitRef(h.id)),
        entryRef('gone'),
        habitRef('gone'),
      ];
      // One shared anchorEnds, asked in a scrambled order, keeps the ends it worked out along the way.
      const scrambled = [...refs].sort((a, b) => hash(`${seed}${a.id}`) - hash(`${seed}${b.id}`));
      const endOf = anchorEnds(data);
      expect(scrambled.map(endOf), `seed ${seed}`).toEqual(scrambled.map((r) => oldAnchorEnd(data, r)));
      expect(refs.map((r) => anchorEnd(data, r)), `seed ${seed}`).toEqual(refs.map((r) => oldAnchorEnd(data, r)));

      for (const exclude of [undefined, habits[seed % Math.max(1, habits.length)]?.id]) {
        expect(
          refs.map((r) => stackTail(data, r, exclude)?.id),
          `seed ${seed}`,
        ).toEqual(refs.map((r) => oldStackTail(data, r, exclude)?.id));
      }
    }
  });

  it('orders a 20,000-deep chain without recursion, the same as the recursive walk', () => {
    const depth = 20_000;
    const chain = Array.from({ length: depth }, (_, i) =>
      makeHabit({ id: `c${i}`, anchor: i === 0 ? entryRef('e1') : habitRef(`c${i - 1}`) }),
    );
    const data = makeData({ habits: chain });
    const started = performance.now();
    const stacks = dayStacks(data);
    const endOf = anchorEnds(data);
    const times = chain.map((h) => h.timeMin ?? endOf(h.anchor));
    const tail = stackTail(data, entryRef('e1'));
    const lastEnd = anchorEnd(data, habitRef(`c${depth - 1}`));
    const elapsed = performance.now() - started;

    // The recursive walk visits c0, c1, … in order; each habit starts 2 minutes after the one before.
    expect(stacks.find((s) => s.entry.id === 'e1')?.habits.map((h) => h.id)).toEqual(chain.map((h) => h.id));
    expect(times.every((t, i) => t === (hm(7) + 2 * i) % 1440)).toBe(true);
    expect(tail?.id).toBe(`c${depth - 1}`);
    expect(lastEnd).toBe((hm(7) + 2 * depth) % 1440);
    expect(elapsed).toBeLessThan(2000);
  });
});

// ---------- the recursive walks dayStacks, anchorEnd and stackTail replaced ----------
// Kept here only, as the reference the iterative versions must match.

const OLD_HABIT_MINUTES = 2;
const oldWrapMin = (m: number) => ((m % 1440) + 1440) % 1440;

function oldEndOf(data: AppData, ref: AnchorRef, seen: Set<string>): number | undefined {
  if (ref.type === 'entry') {
    const e = data.entries[ref.id];
    return e?.timeMin === undefined ? undefined : oldWrapMin(e.timeMin + (e.durationMin ?? 0));
  }
  const h = data.habits[ref.id];
  if (!h || seen.has(h.id)) return undefined;
  seen.add(h.id);
  const start = h.timeMin ?? oldEndOf(data, h.anchor, seen);
  return start === undefined ? undefined : oldWrapMin(start + OLD_HABIT_MINUTES);
}

const oldAnchorEnd = (data: AppData, ref: AnchorRef) => oldEndOf(data, ref, new Set());
const oldEffectiveTime = (data: AppData, h: Habit) => h.timeMin ?? oldEndOf(data, h.anchor, new Set([h.id]));

function oldDayStacks(data: AppData): DayStack[] {
  const seen = new Set<string>();
  const collect = (ref: AnchorRef, out: Habit[]) => {
    for (const h of childrenOf(data, ref)) {
      if (seen.has(h.id)) continue;
      seen.add(h.id);
      out.push(h);
      collect({ type: 'habit', id: h.id }, out);
    }
  };
  return sortedEntries(data.entries).map((entry) => {
    const habits: Habit[] = [];
    collect({ type: 'entry', id: entry.id }, habits);
    return { entry, habits };
  });
}

function oldStackTail(data: AppData, ref: AnchorRef, excludeHabitId?: string): Habit | undefined {
  let tail: Habit | undefined;
  let cur = ref;
  const seen = new Set<string>();
  for (;;) {
    const last = childrenOf(data, cur)
      .filter((h) => h.id !== excludeHabitId && !seen.has(h.id))
      .at(-1);
    if (!last) return tail;
    seen.add(last.id);
    tail = last;
    cur = { type: 'habit', id: last.id };
  }
}

/** A deterministic hash, for a scrambled but repeatable order. */
function hash(s: string): number {
  let h = 2166136261;
  for (let i = 0; i < s.length; i++) h = Math.imul(h ^ s.charCodeAt(i), 16777619);
  return h >>> 0;
}

/** Up to 40 habits over a handful of entries, from a seeded LCG: anchors to entries (archived ones and
 *  missing ones too), to other habits (itself, loops, missing ones), with few stackOrder and createdAt
 *  values so ties are common, some retired, some with their own time, fractional entry durations. */
function randomForest(seed: number): AppData {
  let s = seed >>> 0;
  const r = () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s / 2 ** 32;
  };
  const pick = <T,>(xs: readonly T[]): T => xs[Math.floor(r() * xs.length)] as T;
  const entryIds = ['e1', 'e2', 'e3', 'e4', 'e5'].slice(0, 1 + Math.floor(r() * 5));
  const entries = [
    wake(),
    ...entryIds.map((id, i) =>
      makeEntry({
        id,
        order: pick([2000, 3000, 3000, 4000]) + i,
        ...(r() < 0.7 ? { timeMin: Math.floor(r() * 1440) } : {}),
        ...(r() < 0.5 ? { durationMin: pick([0, 5, 2.5, 0.1, 30]) } : {}),
        ...(r() < 0.15 ? { archivedAt: NOW_ISO } : {}),
      }),
    ),
    sleep(),
  ];
  const count = Math.floor(r() * 41);
  const habitIds = Array.from({ length: count }, (_, i) => `h${i}`);
  const habits = habitIds.map((id) => {
    const roll = r();
    const anchor: AnchorRef =
      roll < 0.4
        ? entryRef(pick([...entryIds, 'wake', 'sleep', 'gone']))
        : roll < 0.95
          ? habitRef(pick(habitIds))
          : habitRef('gone');
    return makeHabit({
      id,
      anchor,
      stackOrder: pick([0, 1, 1, 2]),
      createdAt: pick(['2026-01-01T00:00:00.000Z', '2026-01-02T00:00:00.000Z']),
      lifecycle: pick(['active', 'active', 'paused', 'retired'] as const),
      ...(r() < 0.2 ? { timeMin: Math.floor(r() * 1440) } : {}),
    });
  });
  return makeData({ entries, habits });
}

describe('wouldCycle', () => {
  it('is true when the anchor chain reaches the habit', () => {
    const data = world();
    expect(wouldCycle(data, 'hA', habitRef('hB'))).toBe(true);
    expect(wouldCycle(data, 'hA', habitRef('hA'))).toBe(true);
    expect(wouldCycle(data, 'hB', habitRef('hA'))).toBe(false);
    expect(wouldCycle(data, 'hA', entryRef('e1'))).toBe(false);
    expect(wouldCycle(data, 'hA', habitRef('hD'))).toBe(false);
  });

  it('treats an existing loop as a cycle', () => {
    const data = makeData({
      habits: [makeHabit({ id: 'x', anchor: habitRef('y') }), makeHabit({ id: 'y', anchor: habitRef('x') })],
    });
    expect(wouldCycle(data, 'new', habitRef('x'))).toBe(true);
  });
});

describe('anchorCandidates', () => {
  it('scores per the table and orders by score, then day order', () => {
    const { ranked } = anchorCandidates(world(), readingDraft, TODAY);
    expect(ranked.map((c) => [c.ref.id, c.score])).toEqual([
      ['e2', 6], // daily 3, same place 2, cà phê ↔ đọc 1
      ['hA', 5], // daily 3, same place 2
      ['hC', 5],
      ['hD', 5],
      ['wake', 4], // daily 3, event 1
      ['e1', 3], // daily 3 (rated + adds a reason, not points)
      ['e3', 2], // daily 3, same place 2, often rushed −3
      ['e5', 1], // daily 3, rated − −2
      ['e6', -2], // daily 3, vague −5
    ]);
    expect(byId(ranked, 'e2')?.reasons).toEqual(['daily', 'sameLocation', 'naturalPair']);
    expect(byId(ranked, 'wake')?.reasons).toEqual(['daily', 'event']);
    expect(byId(ranked, 'e1')?.reasons).toEqual(['daily', 'ratedPlus']);
    expect(byId(ranked, 'e3')?.reasons).toEqual(['daily', 'sameLocation', 'ratedPlus', 'oftenRushed']);
    expect(byId(ranked, 'e5')?.reasons).toEqual(['daily', 'ratedMinus']);
    expect(byId(ranked, 'e6')?.reasons).toEqual(['daily', 'vague']);
  });

  it('scores a place typed as "ở bàn ăn" as the same place as "bàn ăn"', () => {
    const { ranked } = anchorCandidates(world(), { ...readingDraft, location: 'ở bàn ăn' }, TODAY);
    expect(byId(ranked, 'e2')?.reasons).toContain('sameLocation');
  });

  it('describes each candidate', () => {
    const { ranked } = anchorCandidates(world(), readingDraft, TODAY);
    expect(byId(ranked, 'e2')).toMatchObject({
      ref: entryRef('e2'),
      label: 'Pha cà phê',
      kind: 'action',
      timeMin: hm(7),
      location: 'bàn ăn',
      schedule: { kind: 'daily' },
      gap: [],
    });
    expect(byId(ranked, 'hA')).toMatchObject({
      ref: habitRef('hA'),
      label: 'Mở sách, đọc 1 trang',
      kind: 'habit',
      timeMin: hm(7, 5),
      consistency: { done: 14, needed: 10, window: 14, full: true },
    });
  });

  it('puts anchors that miss some of the habit days in needsOverride, with the gap', () => {
    const { ranked, needsOverride } = anchorCandidates(world(), readingDraft, TODAY);
    expect(ids(ranked)).not.toContain('e4');
    expect(needsOverride).toHaveLength(1);
    expect(needsOverride[0]).toMatchObject({ ref: entryRef('e4'), gap: [0, 6], reasons: ['frequencyGap'] });
    // A weekday habit is covered by the same entry.
    const weekday = anchorCandidates(world(), { ...readingDraft, schedule: { kind: 'weekdays' } }, TODAY);
    expect(ids(weekday.ranked)).toContain('e4');
    expect(weekday.needsOverride).toEqual([]);
  });

  it('applies the vague penalty', () => {
    const { ranked } = anchorCandidates(world(), readingDraft, TODAY);
    const vague = byId(ranked, 'e6');
    expect(vague?.reasons).toContain('vague');
    expect(ranked.at(-1)?.ref.id).toBe('e6');
  });

  it('marks unavailable habits and the sleep bookend with their reasons, and skips paused and retired', () => {
    const { ranked, needsOverride, unavailable } = anchorCandidates(world(), readingDraft, TODAY);
    expect(ids(unavailable)).toEqual(['hB', 'sleep']);
    expect(byId(unavailable, 'hB')?.reasons.at(-1)).toBe('notConsistent');
    // hB is 3 days old and done every time: counted over its 3 times, not 3 out of 14.
    expect(byId(unavailable, 'hB')?.consistency).toEqual({ done: 3, needed: 10, window: 3, full: false });
    expect(byId(unavailable, 'sleep')?.reasons).toEqual(['sleep']);
    const all = [...ids(ranked), ...ids(needsOverride), ...ids(unavailable)];
    expect(all).not.toContain('hP');
    expect(all).not.toContain('hR');
    expect(ids(ranked)).not.toContain('sleep');
  });

  it('lowers the anchor the draft marked as rushed', () => {
    const rushed = { ...readingDraft, anchor: entryRef('e2'), anchorRushed: true };
    const { ranked } = anchorCandidates(world(), rushed, TODAY);
    expect(byId(ranked, 'e2')).toMatchObject({ score: 3 });
    expect(byId(ranked, 'e2')?.reasons).toContain('oftenRushed');
    expect(ids(ranked).slice(0, 3)).toEqual(['hA', 'hC', 'hD']);
  });

  it('in re-anchor mode leaves out the habit and everything stacked on it', () => {
    const draft = makeDraft({ mode: 'reanchor', reanchorHabitId: 'hC', schedule: { kind: 'daily' } });
    const { ranked, unavailable } = anchorCandidates(world(), draft, TODAY);
    const all = [...ids(ranked), ...ids(unavailable)];
    expect(all).not.toContain('hC');
    expect(all).not.toContain('hD');
    expect(all).toContain('hA');
  });

  it('without a location or behavior in the draft, drops those terms', () => {
    const { ranked } = anchorCandidates(world(), makeDraft({ schedule: { kind: 'daily' } }), TODAY);
    expect(byId(ranked, 'e2')).toMatchObject({ score: 3, reasons: ['daily'] });
  });
});

describe('rankFirstHabitAnchors', () => {
  it('ranks daily entries without the location and pair terms, excluding sleep, − and vague', () => {
    const top = rankFirstHabitAnchors(world(), TODAY);
    expect(top.map((c) => [c.ref.id, c.score])).toEqual([
      ['wake', 4],
      ['e1', 3],
      ['e2', 3],
    ]);
    expect(top[1]?.reasons).toEqual(['daily', 'ratedPlus']);
    // Asking for more than the 4 daily entries lets the weekday entry join, ranked last.
    expect(rankFirstHabitAnchors(world(), TODAY, 10).map((c) => c.ref.id)).toEqual(['wake', 'e1', 'e2', 'e3', 'e4']);
  });

  it('falls back to weekday entries when fewer than n daily ones exist', () => {
    const data = makeData({
      entries: [
        wake({ rating: '-' }),
        makeEntry({ id: 'd1', order: 2000, label: 'Đánh răng' }),
        makeEntry({ id: 'wd', order: 3000, label: 'Mở laptop', schedule: { kind: 'weekdays' } }),
        makeEntry({ id: 'we', order: 4000, label: 'Đi chợ', schedule: { kind: 'weekends' } }),
        sleep(),
      ],
    });
    expect(rankFirstHabitAnchors(data, TODAY).map((c) => c.ref.id)).toEqual(['d1', 'wd']);
    expect(rankFirstHabitAnchors(data, TODAY, 1).map((c) => c.ref.id)).toEqual(['d1']);
  });

  it('returns nothing when no entry is eligible', () => {
    const data = makeData({ entries: [wake({ rating: '-' }), sleep()] });
    expect(rankFirstHabitAnchors(data, TODAY)).toEqual([]);
  });
});

describe('spreadFirstHabitAnchors', () => {
  type Row = [label: string, timeMin: number | undefined, rating: Rating | null, schedule?: Schedule];

  /** Bookends around `rows`, in that order; the wake bookend at 06:20 unless given. */
  function dayOf(rows: Row[], wakeOver: Parameters<typeof wake>[0] = {}): AppData {
    return makeData({
      entries: [
        wake({ timeMin: hm(6, 20), rating: '=', ...wakeOver }),
        ...rows.map(([label, timeMin, rating, schedule]: Row, i) =>
          makeEntry({ id: `e${i + 1}`, order: 2000 + i * 1000, label, timeMin, rating, ...(schedule ? { schedule } : {}) }),
        ),
        sleep({ timeMin: hm(23, 30), rating: '+' }),
      ],
    });
  }

  const WEEKDAYS: Schedule = { kind: 'weekdays' };
  /** The day O5 was drawn on: 15 entries between the bookends, 6 '+', 6 '=' and 3 '−'. */
  const sampleRows: Row[] = [
    ['Uống cốc nước', hm(6, 20), '+'],
    ['Lướt điện thoại trên giường', hm(6, 25), '-'],
    ['Tắt báo thức', hm(6, 35), '='],
    ['Đánh răng', hm(6, 50), '+'],
    ['Pha cà phê', hm(7), '='],
    ['Ăn sáng', hm(7, 15), '+'],
    ['Chạy xe đi làm', hm(7, 45), '=', WEEKDAYS],
    ['Mở laptop', hm(8, 30), '='],
    ['Ăn trưa', hm(12), '+'],
    ['Lướt facebook sau bữa trưa', hm(12, 30), '-'],
    ['Hết giờ làm', hm(17, 30), '='],
    ['Về đến nhà', hm(18, 15), '='],
    ['Ăn tối', hm(19), '+'],
    ['Xem youtube trên sofa', hm(21), '-'],
    ['Lên giường', hm(22, 30), '+'],
  ];
  const labels = (list: Candidate[]) => list.map((c) => c.label);

  it('picks one entry per part of the day on the sample day, the rest in day order', () => {
    const { top, rest } = spreadFirstHabitAnchors(dayOf(sampleRows));
    expect(top.map((c) => [c.label, c.timeMin])).toEqual([
      ['Uống cốc nước', hm(6, 20)],
      ['Ăn trưa', hm(12)],
      ['Ăn tối', hm(19)],
    ]);
    // Daily entries only, so not "Chạy xe đi làm"; never a '−' entry or the sleep bookend.
    expect(labels(rest)).toEqual([
      'Thức dậy',
      'Tắt báo thức',
      'Đánh răng',
      'Pha cà phê',
      'Ăn sáng',
      'Mở laptop',
      'Hết giờ làm',
      'Về đến nhà',
      'Lên giường',
    ]);
  });

  it('takes the earliest timed entry of each part when nothing is rated, the wake bookend last', () => {
    const unrated = sampleRows.map(([label, time, , schedule]): Row => [label, time, null, schedule]);
    const { top, rest } = spreadFirstHabitAnchors(dayOf(unrated, { rating: null }));
    // 17:30 is after 17:00, so "Hết giờ làm" is the evening's.
    expect(labels(top)).toEqual(['Uống cốc nước', 'Ăn trưa', 'Hết giờ làm']);
    expect(rest).toHaveLength(12);
  });

  it('still gives three when every entry falls in one part of the day', () => {
    const data = dayOf([
      ['a', hm(6, 45), '='],
      ['b', hm(7), '='],
      ['c', hm(7, 15), '='],
      ['d', hm(7, 30), '='],
    ]);
    const { top, rest } = spreadFirstHabitAnchors(data);
    expect(labels(top)).toEqual(['a', 'b', 'c']);
    expect(labels(rest)).toEqual(['Thức dậy', 'd']);
  });

  it('puts an entry without a time in the part of the nearest timed entry above it', () => {
    const data = dayOf([
      ['Đánh răng', hm(6, 45), '='],
      // Not usable itself, but its time still says where the day is.
      ['Ăn trưa', hm(12), '-'],
      ['Rửa bát', undefined, '='],
      ['Ăn tối', hm(19), '='],
    ]);
    const { top } = spreadFirstHabitAnchors(data);
    expect(top.map((c) => [c.label, c.timeMin])).toEqual([
      ['Đánh răng', hm(6, 45)],
      ['Rửa bát', undefined],
      ['Ăn tối', hm(19)],
    ]);
  });

  it('breaks a tie by +, then a time of its own, then anything but the wake bookend', () => {
    const tie = (rows: Row[]) => labels(spreadFirstHabitAnchors(dayOf(rows), 1).top);
    expect(tie([['Uống cốc nước', hm(6, 20), '=']])).toEqual(['Uống cốc nước']);
    expect(
      tie([
        ['Tắt báo thức', hm(6, 35), '='],
        ['Đánh răng', hm(6, 50), '+'],
      ]),
    ).toEqual(['Đánh răng']);
    expect(
      tie([
        ['Vươn vai', undefined, '='],
        ['Tắt báo thức', hm(6, 35), '='],
      ]),
    ).toEqual(['Tắt báo thức']);
    // A higher score still wins over all of these.
    const event = dayOf([['Đánh răng', hm(6, 50), '+']], { kind: 'event', label: 'Chuông báo thức reo' });
    expect(labels(spreadFirstHabitAnchors(event, 1).top)).toEqual(['Chuông báo thức reo']);
  });

  it('falls back to weekday entries when fewer than n are daily', () => {
    const data = dayOf(
      [
        ['Lướt điện thoại trên giường', undefined, '-'],
        ['Chạy xe đi làm', hm(7, 45), '=', WEEKDAYS],
        ['Ăn trưa', hm(12), '+'],
      ],
      { rating: '-' },
    );
    const { top, rest } = spreadFirstHabitAnchors(data);
    expect(top.map((c) => [c.label, c.schedule.kind])).toEqual([
      ['Chạy xe đi làm', 'weekdays'],
      ['Ăn trưa', 'daily'],
    ]);
    expect(rest).toEqual([]);
  });

  it('returns nothing when no entry is eligible', () => {
    const data = makeData({ entries: [wake({ rating: '-' }), sleep()] });
    expect(spreadFirstHabitAnchors(data)).toEqual({ top: [], rest: [] });
  });

  it('leaves rankFirstHabitAnchors as it was on the same day', () => {
    expect(labels(rankFirstHabitAnchors(dayOf(sampleRows), TODAY))).toEqual(['Thức dậy', 'Uống cốc nước', 'Tắt báo thức']);
  });
});

describe('suggestReanchor', () => {
  it('suggests the previous active entry, else the wake entry', () => {
    const data = world();
    expect(suggestReanchor(data, 'e3')).toEqual(entryRef('e2'));
    expect(suggestReanchor(data, 'e1')).toEqual(entryRef('wake'));
    expect(suggestReanchor(data, 'missing')).toEqual(entryRef('wake'));
  });

  it('skips archived entries', () => {
    const data = world();
    const archived = { ...data, entries: { ...data.entries, e2: { ...data.entries.e2, archivedAt: TODAY } } } as AppData;
    expect(suggestReanchor(archived, 'e3')).toEqual(entryRef('e1'));
  });
});

describe('issuesFor', () => {
  it('reports a frequency gap, a paused anchor habit and a different location', () => {
    const data = makeData({
      entries: [wake(), makeEntry({ id: 'wd', order: 2000, schedule: { kind: 'weekdays' }, location: 'văn phòng' }), sleep()],
      habits: [
        makeHabit({ id: 'p', anchor: entryRef('wd'), lifecycle: 'paused', pauses: [{ from: back(1) }], location: 'văn phòng' }),
        makeHabit({ id: 'c', anchor: habitRef('p'), location: 'nhà' }),
      ],
    });
    expect(issuesFor(data, habitIn(data, 'p'), TODAY)).toEqual([{ code: 'frequencyGap', days: [0, 6] }]);
    expect(issuesFor(data, habitIn(data, 'c'), TODAY)).toEqual([
      { code: 'anchorPaused' },
      { code: 'locationDiffers', anchorLocation: 'văn phòng' },
    ]);
  });

  it('has no issue when everything lines up (location compared normalized)', () => {
    const data = makeData({ habits: [makeHabit({ id: 'h', location: '  Bàn ăn ' })] });
    expect(issuesFor(data, habitIn(data, 'h'), TODAY)).toEqual([]);
  });

  it('does not report "ở bàn ăn" against the anchor\'s "bàn ăn" as a different place', () => {
    const data = makeData({ habits: [makeHabit({ id: 'h', location: 'ở bàn ăn' })] });
    expect(issuesFor(data, habitIn(data, 'h'), TODAY)).toEqual([]);
  });
});

describe('assertAnchorTarget', () => {
  const code = (f: () => void) => {
    try {
      f();
      return 'ok';
    } catch (e) {
      return isDomainError(e) ? e.code : 'other';
    }
  };
  it('accepts active entries and consistent habits', () => {
    expect(code(() => assertAnchorTarget(world(), entryRef('e3'), TODAY))).toBe('ok');
    expect(code(() => assertAnchorTarget(world(), habitRef('hA'), TODAY))).toBe('ok');
  });
  it('rejects the sleep bookend, missing targets, cycles and inconsistent habits', () => {
    const data = world();
    expect(code(() => assertAnchorTarget(data, entryRef('sleep'), TODAY))).toBe('ANCHOR_NOT_ELIGIBLE');
    expect(code(() => assertAnchorTarget(data, entryRef('missing'), TODAY))).toBe('NOT_FOUND');
    expect(code(() => assertAnchorTarget(data, habitRef('hR'), TODAY))).toBe('NOT_FOUND');
    expect(code(() => assertAnchorTarget(data, habitRef('hD'), TODAY, ['hC']))).toBe('ANCHOR_CYCLE');
    expect(code(() => assertAnchorTarget(data, habitRef('hB'), TODAY))).toBe('ANCHOR_NOT_ELIGIBLE');
    expect(code(() => assertAnchorTarget(data, habitRef('hP'), TODAY))).toBe('ANCHOR_NOT_ELIGIBLE');
  });
});

describe('entries with a live break plan (SPEC §13.6)', () => {
  const plan = (id: string, entryId: string, status: BreakPlan['status'] = 'active'): BreakPlan => ({
    id,
    entryId,
    cue: { feelings: [] },
    invisible: [{ id: `${id}-t`, text: 'Gỡ app khỏi màn hình chính', createdAt: NOW_ISO }],
    difficult: [],
    events: [],
    reviews: [],
    startDate: back(3),
    status,
    ...(status === 'active' ? { reviewOn: back(-4) } : { endedAt: NOW_ISO }),
    createdAt: NOW_ISO,
    updatedAt: NOW_ISO,
  });
  const withPlans = (data: AppData, ...plans: BreakPlan[]): AppData => ({
    ...data,
    breakPlans: Object.fromEntries(plans.map((p) => [p.id, p])),
  });
  const rerate = (data: AppData, id: string, rating: '+' | '=' | '-'): AppData => {
    const e = data.entries[id];
    return e ? { ...data, entries: { ...data.entries, [id]: { ...e, rating } } } : data;
  };
  const caught = (f: () => void): unknown => {
    try {
      f();
    } catch (e) {
      return e;
    }
    return undefined;
  };

  it('anchorCandidates puts the entry in unavailable with breakPlan and score 0', () => {
    const { ranked, needsOverride, unavailable } = anchorCandidates(withPlans(world(), plan('p', 'e5')), readingDraft, TODAY);
    expect(byId(unavailable, 'e5')).toMatchObject({ ref: entryRef('e5'), score: 0, reasons: ['breakPlan'], label: 'Lướt điện thoại' });
    expect(ids(ranked)).not.toContain('e5');
    expect(ids(needsOverride)).not.toContain('e5');
    // Without the plan it is an ordinary (low-scored) candidate.
    expect(ids(anchorCandidates(world(), readingDraft, TODAY).ranked)).toContain('e5');
  });

  it('habits already under the entry stay candidates; an ended plan changes nothing', () => {
    const live = anchorCandidates(withPlans(world(), plan('p', 'e2')), readingDraft, TODAY);
    expect(byId(live.unavailable, 'e2')?.reasons).toEqual(['breakPlan']);
    expect(ids(live.ranked)).toContain('hA');
    const ended = anchorCandidates(withPlans(world(), plan('p', 'e2', 'ended')), readingDraft, TODAY);
    expect(anchorCandidates(world(), readingDraft, TODAY)).toEqual(ended);
  });

  it('rankFirstHabitAnchors excludes the entry, even after re-rating it to =', () => {
    const rerated = rerate(world(), 'e5', '=');
    expect(ids(rankFirstHabitAnchors(rerated, TODAY, 10))).toContain('e5');
    expect(ids(rankFirstHabitAnchors(withPlans(rerated, plan('p', 'e5')), TODAY, 10))).not.toContain('e5');
    expect(ids(rankFirstHabitAnchors(withPlans(world(), plan('p', 'e1')), TODAY))).toEqual(['wake', 'e2', 'e3']);
  });

  it('assertAnchorTarget throws ANCHOR_NOT_ELIGIBLE {reason: breakPlan} for the entry, not for habits under it', () => {
    const data = withPlans(world(), plan('p', 'e2'));
    const err = caught(() => assertAnchorTarget(data, entryRef('e2'), TODAY));
    expect(isDomainError(err, 'ANCHOR_NOT_ELIGIBLE')).toBe(true);
    expect(isDomainError(err) ? err.detail : undefined).toEqual({ anchor: entryRef('e2'), reason: 'breakPlan' });
    expect(caught(() => assertAnchorTarget(data, habitRef('hA'), TODAY))).toBeUndefined();
    expect(caught(() => assertAnchorTarget(withPlans(world(), plan('p', 'e2', 'ended')), entryRef('e2'), TODAY))).toBeUndefined();
  });

  it('suggestReanchor walks upward past entries with a live plan', () => {
    expect(suggestReanchor(withPlans(world(), plan('p', 'e2')), 'e3')).toEqual(entryRef('e1'));
    expect(suggestReanchor(withPlans(world(), plan('p1', 'e1'), plan('p2', 'e2')), 'e3')).toEqual(entryRef('wake'));
    expect(suggestReanchor(withPlans(world(), plan('p', 'e2', 'ended')), 'e3')).toEqual(entryRef('e2'));
  });
});
