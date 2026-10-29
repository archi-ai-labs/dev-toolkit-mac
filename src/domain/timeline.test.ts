import { describe, expect, it } from 'vitest';
import { livePlanFor, planRow } from './breakPlan';
import { moveEntry, retireHabit } from './commands';
import { habitStats, habitStatsFor } from './rhythm';
import { addDays } from './time';
import { buildTimeline, nextUp } from './timeline';
import { makeBackup, parseBackup } from './validation';
import {
  NOW_ISO,
  TODAY,
  back,
  checkIn,
  doneRange,
  entryRef,
  habitRef,
  hm,
  makeCtx,
  makeData,
  makeEntry,
  makeHabit,
  sleep,
  wake,
} from './testFactories';
import type { AppData, BreakPlan, Habit, PlanEvent, ScorecardEntry, TimelineItem } from './types';
import { votes } from './votes';

const NONE: ReadonlySet<string> = new Set();
const build = (data: AppData, nowMin: number, expanded: ReadonlySet<string> = NONE) =>
  buildTimeline(data, TODAY, nowMin, { expandedRuns: expanded });

/** Compact view of the item sequence. */
function seq(items: readonly TimelineItem[]): string[] {
  return items.map((it) => {
    switch (it.kind) {
      case 'entry':
        return `E:${it.entry.id}`;
      case 'habit':
        return `H:${it.habit.id}`;
      case 'now':
        return 'now';
      case 'gap':
        return `gap:${it.minutes}`;
      case 'collapsed':
        return `C:${it.entryIds.join(',')}`;
      case 'sleep':
        return `sleep:${it.minutes}`;
      case 'orphans':
        return `O:${it.habits.map((o) => o.habit.id).join(',')}`;
    }
  });
}

const entryItem = (items: readonly TimelineItem[], id: string) =>
  items.find((it): it is Extract<TimelineItem, { kind: 'entry' }> => it.kind === 'entry' && it.entry.id === id);
const habitItem = (items: readonly TimelineItem[], id: string) =>
  items.find((it): it is Extract<TimelineItem, { kind: 'habit' }> => it.kind === 'habit' && it.habit.id === id);

/** wake 06:30, e1 07:00, e2 07:15, sleep 23:00. */
const dayOf = (extra: ScorecardEntry[] = []) => [
  wake(),
  makeEntry({ id: 'e1', order: 2000, label: 'Pha cà phê', timeMin: hm(7), location: 'bàn ăn' }),
  makeEntry({ id: 'e2', order: 3000, label: 'Ăn sáng', timeMin: hm(7, 15), location: 'bàn ăn' }),
  ...extra,
  sleep(),
];
// Before wake: never bracketed, so no now marker unless a test asks for one.
const EARLY = hm(5);

describe('stacks', () => {
  const habits: Habit[] = [
    makeHabit({ id: 'h1', anchor: entryRef('e1'), stackOrder: 1 }),
    makeHabit({ id: 'h2', anchor: habitRef('h1'), stackOrder: 1 }),
    makeHabit({ id: 'h3', anchor: entryRef('e1'), stackOrder: 2 }),
    makeHabit({ id: 'h4', anchor: habitRef('h2'), stackOrder: 1 }),
  ];

  it('keeps a two-deep chain contiguous right after its anchor, depth-first', () => {
    const items = build(makeData({ entries: dayOf(), habits }), EARLY);
    expect(seq(items)).toEqual(['E:wake', 'E:e1', 'H:h1', 'H:h2', 'H:h4', 'H:h3', 'E:e2', 'gap:945', 'E:sleep', 'sleep:450']);
    expect(habitItem(items, 'h1')).toMatchObject({ chained: false, anchorLabel: 'Pha cà phê', anchorKind: 'action' });
    expect(habitItem(items, 'h2')).toMatchObject({ chained: true, anchorKind: 'habit', anchorLabel: 'h1 2 phút' });
    expect(habitItem(items, 'h4')?.chained).toBe(true);
  });

  it('orders siblings by stackOrder, then createdAt', () => {
    const siblings = [
      makeHabit({ id: 'late', anchor: entryRef('e1'), stackOrder: 1, createdAt: '2026-10-02T00:00:00.000Z' }),
      makeHabit({ id: 'early', anchor: entryRef('e1'), stackOrder: 1, createdAt: '2026-10-01T00:00:00.000Z' }),
      makeHabit({ id: 'first', anchor: entryRef('e1'), stackOrder: 0 }),
    ];
    expect(seq(build(makeData({ entries: dayOf(), habits: siblings }), EARLY)).slice(1, 5)).toEqual([
      'E:e1',
      'H:first',
      'H:early',
      'H:late',
    ]);
  });

  it('moving the anchor entry moves the whole chain', () => {
    const data = makeData({ entries: dayOf(), habits });
    const moved = moveEntry(data, { id: 'e1', dir: 'down' }, makeCtx());
    expect(seq(build(moved, EARLY)).slice(0, 7)).toEqual(['E:wake', 'E:e2', 'E:e1', 'H:h1', 'H:h2', 'H:h4', 'H:h3']);
  });

  it('includes paused habits, hides retired ones while their check-ins still count as votes', () => {
    const list = [
      makeHabit({ id: 'p', anchor: entryRef('e1'), lifecycle: 'paused', pauses: [{ from: back(1) }] }),
      makeHabit({ id: 'r', anchor: entryRef('e2') }),
    ];
    const data = makeData({ entries: dayOf(), habits: list, checkIns: doneRange('r', back(5), back(1)) });
    const retired = retireHabit(data, { id: 'r' }, makeCtx());
    const items = build(retired, EARLY);
    expect(seq(items)).toContain('H:p');
    expect(seq(items)).not.toContain('H:r');
    expect(items.some((it) => it.kind === 'orphans')).toBe(false);
    expect(votes(retired, 'ident')).toBe(5);
    expect(habitItem(items, 'p')?.stats.today).toBe('paused');
  });
});

describe('habit items', () => {
  it('carries time, stats, isNew, bundle and issues', () => {
    const data = makeData({
      entries: dayOf([makeEntry({ id: 'wd', order: 4000, timeMin: hm(8), schedule: { kind: 'weekdays' }, location: 'xe' })]),
      habits: [
        makeHabit({
          id: 'b',
          anchor: entryRef('e1'),
          startDate: back(6),
          laws: { attractive: { kind: 'bundle', wanted: 'lướt tin 5 phút' } },
        }),
        makeHabit({ id: 'old', anchor: entryRef('wd'), startDate: back(7), location: 'nhà' }),
        makeHabit({ id: 'own', anchor: entryRef('e2'), timeMin: hm(9) }),
      ],
      checkIns: [checkIn('old', TODAY, 'done')],
    });
    const items = build(data, EARLY);
    expect(habitItem(items, 'b')).toMatchObject({
      timeMin: hm(7),
      isNew: true,
      bundle: { text: 'lướt tin 5 phút', unlocked: false },
      issues: [],
    });
    expect(habitItem(items, 'b')?.stats.today).toBe('pending');
    expect(habitItem(items, 'old')).toMatchObject({
      isNew: false,
      timeMin: hm(8),
      issues: [
        { code: 'frequencyGap', days: [0, 6] },
        { code: 'locationDiffers', anchorLocation: 'xe' },
      ],
    });
    expect(habitItem(items, 'old')?.bundle).toBeUndefined();
    expect(habitItem(items, 'own')?.timeMin).toBe(hm(9));

    const done = { ...data, checkIns: { ...data.checkIns, [`b|${TODAY}`]: checkIn('b', TODAY, 'done') } };
    expect(habitItem(build(done, EARLY), 'b')?.bundle).toEqual({ text: 'lướt tin 5 phút', unlocked: true });
  });

  it('marks an entry not scheduled today (2026-10-22 is a Thursday)', () => {
    const data = makeData({
      entries: dayOf([makeEntry({ id: 'we', order: 4000, timeMin: hm(9), schedule: { kind: 'weekends' } })]),
    });
    const items = build(data, EARLY);
    expect(entryItem(items, 'we')?.scheduledToday).toBe(false);
    expect(entryItem(items, 'e1')?.scheduledToday).toBe(true);
  });
});

describe('prep lines', () => {
  it('shows an attached prep under the earlier entry, only for active habits', () => {
    const data = makeData({
      entries: dayOf(),
      habits: [
        makeHabit({ id: 'h', anchor: entryRef('e2'), laws: { easy: { prep: 'Kẹp sẵn bút chì', attachToEntryId: 'e1' } } }),
        makeHabit({
          id: 'p',
          anchor: entryRef('e2'),
          lifecycle: 'paused',
          pauses: [{ from: back(1) }],
          laws: { easy: { prep: 'Để thảm cạnh sofa', attachToEntryId: 'e1' } },
        }),
        makeHabit({ id: 't', anchor: entryRef('e2'), laws: { easy: { prep: 'Mua thảm' } } }),
      ],
    });
    const items = build(data, EARLY);
    expect(entryItem(items, 'e1')?.prepLines).toEqual([{ habitId: 'h', text: 'Kẹp sẵn bút chì' }]);
    expect(entryItem(items, 'e2')?.prepLines).toEqual([]);
    expect(entryItem(items, 'wake')?.prepLines).toEqual([]);
  });

  it('shows a prep only on a day the habit is due', () => {
    const prep = { easy: { prep: 'Để giày chạy cạnh cửa', attachToEntryId: 'e1' } };
    const data = makeData({
      entries: dayOf(),
      habits: [
        makeHabit({ id: 'wd', anchor: entryRef('e2'), schedule: { kind: 'weekdays' }, laws: prep }),
        makeHabit({ id: 'new', anchor: entryRef('e2'), startDate: back(-1), laws: prep }),
      ],
    });
    const lines = (date: string) =>
      entryItem(buildTimeline(data, date, EARLY, { expandedRuns: NONE }), 'e1')?.prepLines.map((p) => p.habitId).sort();
    // Thursday: the weekday habit is due, the other one starts tomorrow.
    expect(lines(TODAY)).toEqual(['wd']);
    // Friday: both. Saturday: only the daily one.
    expect(lines('2026-10-23')).toEqual(['new', 'wd']);
    expect(lines('2026-10-24')).toEqual(['new']);
  });

  it('unlocks the bundle after a bonus check-off before the start date', () => {
    const h = makeHabit({ id: 'b', startDate: back(-1), laws: { attractive: { kind: 'bundle', wanted: 'lướt tin 5 phút' } } });
    const data = makeData({ habits: [h], checkIns: [checkIn('b', TODAY, 'done')] });
    expect(habitItem(build(data, EARLY), 'b')?.bundle).toEqual({ text: 'lướt tin 5 phút', unlocked: true });
  });
});

describe('gaps', () => {
  it('emits a gap item over 120 minutes and zeroes the next entry gap', () => {
    const data = makeData({
      entries: [
        wake(),
        makeEntry({ id: 'a', order: 2000, timeMin: hm(7) }),
        makeEntry({ id: 'b', order: 3000, timeMin: hm(9) }), // exactly 120: no gap item
        makeEntry({ id: 'c', order: 4000, timeMin: hm(11, 1) }), // 121
        makeEntry({ id: 'd', order: 5000 }), // unknown time
        makeEntry({ id: 'e', order: 6000, timeMin: hm(18) }),
        sleep(),
      ],
    });
    // a..e would collapse; expanding the run keeps every row visible.
    const items = build(data, EARLY, new Set(['a']));
    expect(seq(items)).toEqual(['E:wake', 'E:a', 'E:b', 'gap:121', 'E:c', 'E:d', 'E:e', 'gap:300', 'E:sleep', 'sleep:450']);
    expect(entryItem(items, 'wake')?.gapBeforePx).toBe(0);
    expect(entryItem(items, 'a')?.gapBeforePx).toBe(22); // 30 min
    expect(entryItem(items, 'b')?.gapBeforePx).toBe(40);
    expect(entryItem(items, 'c')?.gapBeforePx).toBe(0);
    expect(entryItem(items, 'd')?.gapBeforePx).toBe(0);
    expect(entryItem(items, 'e')?.gapBeforePx).toBe(0);
  });

  it('measures across midnight by the logical day and never goes negative', () => {
    const data = makeData({
      entries: [
        wake(),
        makeEntry({ id: 'late', order: 2000, timeMin: hm(23, 50) }),
        makeEntry({ id: 'after', order: 3000, timeMin: hm(0, 10) }),
        makeEntry({ id: 'back', order: 4000, timeMin: hm(23) }), // out of order: Δ < 0 -> 0
        sleep({ timeMin: hm(0, 30) }),
      ],
    });
    const items = build(data, EARLY);
    expect(entryItem(items, 'after')?.gapBeforePx).toBe(18); // 20 min
    expect(entryItem(items, 'back')?.gapBeforePx).toBe(0);
    expect(seq(items).at(-1)).toBe('sleep:360');
  });
});

describe('now marker', () => {
  const data = makeData({ entries: dayOf() });
  it('is inserted before the first entry later than now when bracketed', () => {
    expect(seq(build(data, hm(7, 5)))).toEqual(['E:wake', 'E:e1', 'now', 'E:e2', 'gap:945', 'E:sleep', 'sleep:450']);
    expect(build(data, hm(7, 5)).find((it) => it.kind === 'now')).toEqual({ kind: 'now', nowMin: hm(7, 5) });
    // Equal to an entry's time: that entry is not later than now.
    expect(seq(build(data, hm(7))).indexOf('now')).toBe(2);
    // After the gap item, directly before the entry.
    expect(seq(build(data, hm(12)))).toEqual(['E:wake', 'E:e1', 'E:e2', 'gap:945', 'now', 'E:sleep', 'sleep:450']);
  });

  it('is absent before the first known time and after the last', () => {
    expect(seq(build(data, hm(5)))).not.toContain('now');
    expect(seq(build(data, hm(23, 30)))).not.toContain('now');
    expect(seq(build(data, hm(2)))).not.toContain('now'); // 02:00 is late in the logical day
  });

  it('needs a known time on both sides', () => {
    const noTimes = makeData({
      entries: [wake({ timeMin: undefined }), makeEntry({ id: 'a', order: 2000, timeMin: hm(9) }), sleep({ timeMin: undefined })],
    });
    expect(seq(build(noTimes, hm(8)))).not.toContain('now');
    expect(seq(build(noTimes, hm(10)))).not.toContain('now');
  });

  it('uses interpolated positions only for the comparison, never as displayed times', () => {
    const data2 = makeData({
      entries: [
        wake(), // 06:30
        makeEntry({ id: 'u1', order: 2000 }), // ~07:30
        makeEntry({ id: 'u2', order: 3000 }), // ~08:30
        makeEntry({ id: 'x', order: 4000, timeMin: hm(9, 30) }),
        sleep(),
      ],
      habits: [makeHabit({ id: 'h', anchor: entryRef('u1') })],
    });
    const items = build(data2, hm(8));
    expect(seq(items).slice(0, 6)).toEqual(['E:wake', 'E:u1', 'H:h', 'now', 'E:u2', 'E:x']);
    expect(entryItem(items, 'u1')?.entry.timeMin).toBeUndefined();
    expect(entryItem(items, 'u2')?.entry.timeMin).toBeUndefined();
    expect(entryItem(items, 'u2')?.gapBeforePx).toBe(0);
    expect(habitItem(items, 'h')?.timeMin).toBeUndefined();
    expect(seq(build(data2, hm(7))).indexOf('now')).toBe(1);
  });
});

describe('collapsed runs', () => {
  // wake, a, b (anchors h), c, d, e, f, g, sleep: d..g is the only quiet run.
  const runDay = (extraHabits: Habit[] = []) =>
    makeData({
      entries: [
        wake(),
        ...['a', 'b', 'c', 'd', 'e', 'f', 'g'].map((id, i) => makeEntry({ id, order: 2000 + i * 1000, timeMin: hm(7, i * 10) })),
        sleep(),
      ],
      habits: [makeHabit({ id: 'h', anchor: entryRef('b') }), ...extraHabits],
    });

  it('collapses 4+ quiet entries that are not next to a habit anchor, the now marker or a bookend', () => {
    const items = build(runDay(), EARLY);
    expect(seq(items)).toEqual(['E:wake', 'E:a', 'E:b', 'H:h', 'E:c', 'C:d,e,f,g', 'gap:900', 'E:sleep', 'sleep:450']);
  });

  it('does not collapse a run once its key is expanded', () => {
    const items = build(runDay(), EARLY, new Set(['d']));
    expect(seq(items)).toContain('E:d');
    expect(items.some((it) => it.kind === 'collapsed')).toBe(false);
  });

  it('does not collapse when the now marker is adjacent and the run gets too short', () => {
    // Now between f (07:50) and g (08:00): f and g are adjacent, leaving d, e.
    const items = build(runDay(), hm(7, 55));
    expect(items.some((it) => it.kind === 'collapsed')).toBe(false);
    expect(seq(items)).toContain('now');
  });

  it('keeps entries with prep lines and entries next to an anchor visible', () => {
    const withPrep = runDay([
      makeHabit({ id: 'p', anchor: entryRef('a'), laws: { easy: { prep: 'Chuẩn bị', attachToEntryId: 'e' } } }),
    ]);
    expect(build(withPrep, EARLY).some((it) => it.kind === 'collapsed')).toBe(false);
    const anchorAtG = runDay([makeHabit({ id: 'q', anchor: entryRef('g') })]);
    expect(build(anchorAtG, EARLY).some((it) => it.kind === 'collapsed')).toBe(false);
  });

  it('shows the whole day until a habit is past its first day', () => {
    const collapses = (habits: Habit[]) =>
      build({ ...runDay(), habits: Object.fromEntries(habits.map((h) => [h.id, h])) }, EARLY).some((it) => it.kind === 'collapsed');
    // No habit yet: nothing folds.
    expect(collapses([])).toBe(false);
    // The only habit starts today, or tomorrow (added after its anchor had passed).
    expect(collapses([makeHabit({ id: 'h', anchor: entryRef('b'), startDate: TODAY })])).toBe(false);
    expect(collapses([makeHabit({ id: 'h', anchor: entryRef('b'), startDate: addDays(TODAY, 1) })])).toBe(false);
    // A retired habit from long ago does not count.
    expect(collapses([makeHabit({ id: 'h', anchor: entryRef('b'), lifecycle: 'retired' })])).toBe(false);
    // From its second day on, the far-off entries fold.
    expect(collapses([makeHabit({ id: 'h', anchor: entryRef('b'), startDate: back(1) })])).toBe(true);
  });

  it('drops gap items inside a collapsed run but keeps the one before it', () => {
    const data = makeData({
      entries: [
        wake(),
        makeEntry({ id: 'a', order: 2000, timeMin: hm(7) }),
        makeEntry({ id: 'b', order: 3000, timeMin: hm(7, 10) }),
        makeEntry({ id: 'c', order: 4000, timeMin: hm(10) }),
        makeEntry({ id: 'd', order: 5000, timeMin: hm(13) }),
        makeEntry({ id: 'e', order: 6000, timeMin: hm(16) }),
        makeEntry({ id: 'f', order: 7000, timeMin: hm(16, 10) }),
        sleep(),
      ],
      habits: [makeHabit({ id: 'h', anchor: entryRef('a') })],
    });
    expect(seq(build(data, EARLY))).toEqual(['E:wake', 'E:a', 'H:h', 'E:b', 'gap:170', 'C:c,d,e,f', 'gap:410', 'E:sleep', 'sleep:450']);
  });
});

describe('sleep band', () => {
  it('spans from sleep to wake when both times are known', () => {
    const data = makeData({ entries: [wake(), sleep({ timeMin: hm(23, 30) })] });
    expect(seq(build(data, EARLY)).at(-1)).toBe('sleep:420');
    const noWake = makeData({ entries: [wake({ timeMin: undefined }), sleep()] });
    expect(build(noWake, EARLY).some((it) => it.kind === 'sleep')).toBe(false);
  });
});

describe('orphans', () => {
  it('collects habits whose anchor cannot be resolved, after a corrupted import', () => {
    const entries = dayOf([makeEntry({ id: 'gone', order: 4000, archivedAt: '2026-10-01T00:00:00.000Z' })]);
    const data = makeData({
      entries,
      habits: [
        makeHabit({ id: 'ok', anchor: entryRef('e1') }),
        makeHabit({ id: 'missing', anchor: entryRef('nope'), createdAt: '2026-10-03T00:00:00.000Z' }),
        makeHabit({ id: 'archived', anchor: entryRef('gone'), createdAt: '2026-10-01T00:00:00.000Z' }),
        makeHabit({ id: 'loopA', anchor: habitRef('loopB'), createdAt: '2026-10-02T00:00:00.000Z' }),
        makeHabit({ id: 'loopB', anchor: habitRef('loopA'), createdAt: '2026-10-02T00:00:00.000Z' }),
        makeHabit({ id: 'retired', anchor: entryRef('nope'), lifecycle: 'retired' }),
      ],
    });
    const items = build(data, EARLY);
    expect(seq(items).at(-1)).toBe('O:archived,loopA,loopB,missing');
    expect(seq(items)).toContain('H:ok');
  });

  // One placed habit and three anchored to an entry that does not exist: one done today after a miss,
  // one done only weeks ago, one never done.
  const orphanDay = () => {
    const habits = [
      makeHabit({ id: 'placed', anchor: entryRef('e1') }),
      ...['o1', 'o2', 'o3'].map((id, i) => makeHabit({ id, anchor: entryRef('nope'), startDate: back(30 + i) })),
    ];
    const checkIns = [
      ...doneRange('o1', back(12), TODAY, [back(4)]),
      checkIn('o1', back(4), 'missed'),
      ...doneRange('o2', back(30), back(20)),
      ...doneRange('placed', back(5), back(1)),
    ];
    return makeData({ entries: dayOf(), habits, checkIns });
  };
  const orphansOf = (items: readonly TimelineItem[]) =>
    items.flatMap((it) => (it.kind === 'orphans' ? it.habits : []));

  it('gives each orphan the stats habitStats gives it alone', () => {
    const data = orphanDay();
    const orphans = orphansOf(build(data, EARLY));
    expect(orphans.map((o) => o.habit.id)).toEqual(['o1', 'o2', 'o3']);
    for (const { habit, stats } of orphans) expect(stats, habit.id).toStrictEqual(habitStats(data, habit, TODAY));
    expect(orphans[0]?.stats.today).toBe('done');
  });

  it('asks the stats it is given once per orphan, so the rows do not each read the check-ins', () => {
    const data = orphanDay();
    const statsOf = habitStatsFor(data, TODAY);
    const asked = new Map<string, number>();
    const counting = (h: Habit) => {
      asked.set(h.id, (asked.get(h.id) ?? 0) + 1);
      return statsOf(h);
    };
    const orphans = orphansOf(buildTimeline(data, TODAY, EARLY, { expandedRuns: NONE, stats: counting }));
    expect(Object.fromEntries(asked)).toEqual({ placed: 1, o1: 1, o2: 1, o3: 1 });
    for (const { habit, stats } of orphans) expect(stats).toBe(statsOf(habit));
  });
});

describe('nextUp', () => {
  const data = makeData({
    entries: dayOf(),
    habits: [
      makeHabit({ id: 'h1', anchor: entryRef('e1') }),
      makeHabit({ id: 'h2', anchor: entryRef('e2') }),
      makeHabit({ id: 'h3', anchor: entryRef('e2'), stackOrder: 2 }),
    ],
  });

  it('is the first pending habit after the now marker', () => {
    expect(nextUp(build(data, hm(7, 5)))).toBe('h2');
  });

  it('skips habits that are already done', () => {
    const done = { ...data, checkIns: { [`h2|${TODAY}`]: checkIn('h2', TODAY, 'done') } };
    expect(nextUp(build(done, hm(7, 5)))).toBe('h3');
  });

  it('falls back to the first pending habit anywhere', () => {
    expect(nextUp(build(data, hm(12)))).toBe('h1');
    expect(nextUp(build(data, EARLY))).toBe('h1');
  });

  it('is undefined when nothing is pending', () => {
    const all = {
      ...data,
      checkIns: Object.fromEntries(['h1', 'h2', 'h3'].map((id) => [`${id}|${TODAY}`, checkIn(id, TODAY, 'done')])),
    };
    expect(nextUp(build(all, hm(7, 5)))).toBeUndefined();
  });
});

describe('break plans (SPEC §13.5)', () => {
  const avoided = (date: string, n = 0): PlanEvent => ({ date, at: `${date}T02:${String(n).padStart(2, '0')}:00.000Z`, type: 'avoided' });
  const plan = (id: string, entryId: string, over: Partial<BreakPlan> = {}): BreakPlan => ({
    id,
    entryId,
    cue: { feelings: [] },
    invisible: [{ id: `${id}-t`, text: 'Chuyển cục sạc ra khỏi phòng ngủ', createdAt: NOW_ISO }],
    difficult: [],
    events: [],
    reviews: [],
    startDate: back(3),
    status: 'active',
    reviewOn: back(-4),
    createdAt: NOW_ISO,
    updatedAt: NOW_ISO,
    ...over,
  });
  const ended = (id: string, entryId: string) => {
    const { reviewOn: _drop, ...rest } = plan(id, entryId, { status: 'ended', endedAt: NOW_ISO });
    return rest;
  };
  const withPlans = (data: AppData, ...plans: BreakPlan[]): AppData => ({
    ...data,
    breakPlans: Object.fromEntries(plans.map((p) => [p.id, p])),
  });

  it('an entry item carries plan iff its entry has a live plan', () => {
    const data = withPlans(makeData({ entries: dayOf() }), plan('p', 'e1'));
    const items = build(data, EARLY);
    expect(entryItem(items, 'e1')?.plan).toMatchObject({ planId: 'p', total: 0, today: 0, recent: 0, strokes: [] });
    expect(entryItem(items, 'e1')?.plan?.line).toEqual({ kind: 'task', lever: 'hide', task: data.breakPlans.p?.invisible[0] });
    const e2 = entryItem(items, 'e2');
    expect(e2 && 'plan' in e2).toBe(false);
  });

  it('an ended plan gives no plan, and leaves the item as in v1', () => {
    const base = makeData({ entries: dayOf() });
    const data = withPlans(base, ended('p', 'e1'));
    const item = entryItem(build(data, EARLY), 'e1');
    expect(item && 'plan' in item).toBe(false);
    expect(build(data, EARLY)).toEqual(build(base, EARLY));
  });

  it('planRow.recent matches the 28-day strokes', () => {
    const events = [avoided(back(40)), avoided(back(28)), avoided(back(27)), avoided(back(1)), avoided(TODAY, 1), avoided(TODAY, 2)];
    const data = withPlans(makeData({ entries: dayOf() }), plan('p', 'e1', { startDate: back(40), events }));
    const row = entryItem(build(data, EARLY), 'e1')?.plan;
    expect(row).toMatchObject({ total: 6, today: 2, recent: 4 });
    expect(row?.recent).toBe(row?.strokes.length);
    expect(row?.strokes.map((s) => s.date)).toEqual([back(27), back(1), TODAY, TODAY]);
  });

  describe('collapsing', () => {
    // wake (anchors h, so the day folds), a..g (07:00–08:00), sleep: b..g is one quiet run, a being
    // next to h's anchor.
    const quietDay = () =>
      makeData({
        entries: [
          wake(),
          ...['a', 'b', 'c', 'd', 'e', 'f', 'g'].map((id, i) => makeEntry({ id, order: 2000 + i * 1000, timeMin: hm(7, i * 10) })),
          sleep(),
        ],
        habits: [makeHabit({ id: 'h', anchor: entryRef('wake') })],
      });

    it('without plans the whole run collapses', () => {
      expect(seq(build(quietDay(), EARLY))).toContain('C:b,c,d,e,f,g');
    });

    it('a live-plan entry and its direct neighbours never collapse', () => {
      const mid = build(withPlans(quietDay(), plan('p', 'd')), EARLY);
      expect(mid.some((it) => it.kind === 'collapsed')).toBe(false);
      const first = build(withPlans(quietDay(), plan('p', 'a')), EARLY);
      expect(seq(first)).toEqual(['E:wake', 'H:h', 'E:a', 'E:b', 'C:c,d,e,f,g', 'gap:900', 'E:sleep', 'sleep:450']);
    });

    it('an ended plan does not keep the entry visible', () => {
      expect(seq(build(withPlans(quietDay(), ended('p', 'd')), EARLY))).toContain('C:b,c,d,e,f,g');
    });

    it('a live plan with no habit yet leaves the whole day showing', () => {
      const day = { ...quietDay(), habits: {} };
      expect(build(withPlans(day, plan('p', 'd')), EARLY).some((it) => it.kind === 'collapsed')).toBe(false);
    });
  });
});

describe('one read of the document per day', () => {
  it('gives the day each habit and entry gives alone: habitStats per row, livePlanFor per entry', () => {
    let rows = 0;
    let planRows = 0;
    for (let seed = 1; seed <= 150; seed++) {
      const data = randomDay(seed);
      for (const nowMin of [EARLY, hm(7, 5), hm(12)]) {
        const items = build(data, nowMin);
        const alone = buildTimeline(data, TODAY, nowMin, {
          expandedRuns: NONE,
          stats: (h) => habitStats(data, h, TODAY),
        });
        expect(items, `seed ${seed}`).toStrictEqual(alone);
        for (const it of items) {
          if (it.kind === 'habit') rows++;
          if (it.kind !== 'entry') continue;
          const live = livePlanFor(data, it.entry.id);
          if (live) planRows++;
          expect(it.plan, `seed ${seed}, ${it.entry.id}`).toStrictEqual(live ? planRow(data, live, TODAY) : undefined);
        }
      }
    }
    expect(rows).toBeGreaterThan(500);
    expect(planRows).toBeGreaterThan(100);
  });

  it('keeps the stats it is given, so the minute tick does not work them out again', () => {
    const habits = [makeHabit({ id: 'h1', anchor: entryRef('e1') }), makeHabit({ id: 'h2', anchor: habitRef('h1') })];
    const data = makeData({ entries: dayOf(), habits, checkIns: doneRange('h1', back(20), back(1)) });
    const statsOf = habitStatsFor(data, TODAY);
    const first = buildTimeline(data, TODAY, hm(7), { expandedRuns: NONE, stats: statsOf });
    const next = buildTimeline(data, TODAY, hm(7, 1), { expandedRuns: NONE, stats: statsOf });
    const stats = (items: TimelineItem[]) => items.flatMap((it) => (it.kind === 'habit' ? [it.stats] : []));
    expect(stats(first).length).toBeGreaterThan(0);
    stats(first).forEach((s, i) => expect(stats(next)[i]).toBe(s));
  });

  it('builds a day of 1000 habits started ten years ago, each done on its start date, in well under a second', () => {
    const start = back(3650);
    const habits = Array.from({ length: 1000 }, (_, i) =>
      makeHabit({ id: `h${i}`, anchor: entryRef(i % 2 ? 'e1' : 'e2'), startDate: start, stackOrder: i }),
    );
    const built = makeData({ entries: dayOf(), habits, checkIns: habits.map((h) => checkIn(h.id, start, 'done')) });
    const parsed = parseBackup(JSON.stringify(makeBackup(built, NOW_ISO, 'test')));
    if (!parsed.ok) throw new Error('the import limits refuse the document');
    const started = performance.now();
    const items = build(parsed.data, EARLY);
    // Before the walks were driven by the check-ins this took about 7 s.
    expect(performance.now() - started).toBeLessThan(1000);
    expect(items.filter((it) => it.kind === 'habit')).toHaveLength(1000);
  });
});

/** A day from a seeded LCG: up to eight entries (some untimed, some archived), up to twelve habits
 *  anchored to entries, to each other and to nothing, with check-ins over the last three weeks, and
 *  plans on the entries, several on one entry, some ended, with events. */
function randomDay(seed: number): AppData {
  let s = seed >>> 0;
  const r = () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s / 2 ** 32;
  };
  const int = (lo: number, hi: number) => lo + Math.floor(r() * (hi - lo + 1));
  const pick = <T,>(xs: readonly T[]): T => xs[Math.floor(r() * xs.length)] as T;
  const entryIds = Array.from({ length: int(1, 8) }, (_, i) => `e${i}`);
  const entries = [
    wake(),
    ...entryIds.map((id, i) =>
      makeEntry({
        id,
        order: 2000 + i * 1000,
        ...(r() < 0.8 ? { timeMin: hm(6, 40) + i * int(5, 90) } : {}),
        ...(r() < 0.1 ? { archivedAt: NOW_ISO } : {}),
        schedule: pick([{ kind: 'daily' }, { kind: 'weekdays' }] as const),
      }),
    ),
    sleep(),
  ];
  const habitIds = Array.from({ length: int(0, 12) }, (_, i) => `h${i}`);
  const habits = habitIds.map((id, i) =>
    makeHabit({
      id,
      anchor: i > 0 && r() < 0.35 ? habitRef(pick(habitIds.slice(0, i))) : entryRef(pick([...entryIds, 'wake', 'gone'])),
      startDate: back(int(-1, 40)),
      stackOrder: int(0, 2),
      lifecycle: pick(['active', 'active', 'active', 'paused', 'retired'] as const),
      ...(r() < 0.2 ? { pauses: [{ from: back(int(0, 10)) }] } : {}),
    }),
  );
  const checkIns = habitIds.flatMap((id) =>
    Array.from({ length: 21 }, (_, k) => back(k)).flatMap((date) =>
      r() < 0.6 ? [r() < 0.85 ? checkIn(id, date, 'done') : checkIn(id, date, 'missed')] : [],
    ),
  );
  const plans: BreakPlan[] = Array.from({ length: int(0, 4) }, (_, i) => ({
    id: `p${i}`,
    entryId: pick(entryIds),
    cue: { feelings: [] },
    invisible: [],
    difficult: [],
    events: Array.from({ length: int(0, 12) }, (_, k) => {
      const date = back(int(0, 30));
      return { date, at: `${date}T0${k % 10}:00:00.000Z`, type: pick(['avoided', 'avoided', 'slip'] as const) };
    }),
    reviews: [],
    startDate: back(30),
    status: pick(['active', 'active', 'ended'] as const),
    createdAt: pick([NOW_ISO, '2026-10-01T00:00:00.000Z']),
    updatedAt: NOW_ISO,
  }));
  return { ...makeData({ entries, habits, checkIns }), breakPlans: Object.fromEntries(plans.map((p) => [p.id, p])) };
}
