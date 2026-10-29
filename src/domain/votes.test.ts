import { describe, expect, it } from 'vitest';
import { appData, byId, done, entry, habit, identity, keyed, missed, skipped, T0 } from './__fixtures__/builders';
import { migrate } from './migrations';
import { reviewWeek, weekSummary } from './review';
import { sortedEntries } from './scorecard';
import { makeDemoData } from './seed';
import { addDays } from './time';
import type { AppData, CheckIn, Habit, IdentitySummary } from './types';
import {
  habitsInDayOrder,
  identitySummaries,
  pace,
  strokeJitter,
  tallyLayout,
  voteStrokes,
  votes,
  votesByIdentity,
} from './votes';

const TODAY = '2026-10-22';
const d = (n: number) => addDays(TODAY, -n);

function data(checkIns: CheckIn[], over: Partial<AppData> = {}): AppData {
  return appData({
    identities: byId(identity('i1', { statement: 'đọc sách', order: 1 }), identity('i2', { statement: 'giữ sức khỏe', order: 2 })),
    entries: byId(entry('e1', { order: 1000 }), entry('e2', { order: 2000 })),
    habits: byId(habit('h1', { identityId: 'i1' }), habit('h2', { identityId: 'i2', anchor: { type: 'entry', id: 'e2' } })),
    checkIns: keyed(...checkIns),
    ...over,
  });
}

describe('votes', () => {
  it('counts done check-ins of the identity only', () => {
    const dt = data([done('h1', d(1)), done('h1', d(2), 'more'), skipped('h1', d(3)), missed('h1', d(4)), done('h2', d(1))]);
    expect(votes(dt, 'i1')).toBe(2);
    expect(votes(dt, 'i2')).toBe(1);
    expect(votes(dt, 'nobody')).toBe(0);
  });

  it('never decreases when a miss is added', () => {
    const before = data([done('h1', d(2)), done('h1', d(3))]);
    const after = { ...before, checkIns: { ...before.checkIns, ...keyed(missed('h1', d(1))) } };
    expect(votes(after, 'i1')).toBe(votes(before, 'i1'));
  });

  it('keeps votes of retired habits and archived identities', () => {
    const dt = data([done('h1', d(1)), done('h1', d(2))]);
    const retired = { ...dt, habits: { ...dt.habits, h1: { ...habit('h1'), lifecycle: 'retired' as const } } };
    const archived = {
      ...retired,
      identities: { ...retired.identities, i1: identity('i1', { archivedAt: '2026-10-21T00:00:00.000Z' }) },
    };
    expect(votes(retired, 'i1')).toBe(2);
    expect(votes(archived, 'i1')).toBe(2);
  });

  it('counts bonus reps on unscheduled days', () => {
    const weekdays = habit('h1', { schedules: [{ from: '2026-10-01', value: { kind: 'weekdays' } }] });
    const dt = data([done('h1', '2026-10-18')], { habits: byId(weekdays) }); // a Sunday
    expect(votes(dt, 'i1')).toBe(1);
  });
});

describe('pace', () => {
  it('counts done check-ins in (today − days, today]', () => {
    const dt = data([done('h1', TODAY), done('h1', d(6)), done('h1', d(7)), done('h1', d(29)), done('h1', d(30)), done('h1', addDays(TODAY, 1))]);
    expect(pace(dt, 'i1', TODAY, 7)).toBe(2);
    expect(pace(dt, 'i1', TODAY, 30)).toBe(4);
  });

  it('ignores misses, skips and other identities', () => {
    const dt = data([missed('h1', d(1)), skipped('h1', d(2)), done('h2', d(1))]);
    expect(pace(dt, 'i1', TODAY, 7)).toBe(0);
  });
});

describe('voteStrokes', () => {
  it('is chronological by date then loggedAt, filtered by habit or identity', () => {
    const late = { ...done('h1', d(1)), loggedAt: `${d(1)}T23:00:00.000Z` };
    const backfilled = { ...done('h2', d(1)), loggedAt: `${TODAY}T08:00:00.000Z` };
    const dt = data([late, done('h1', d(3)), backfilled, done('h1', TODAY)]);
    expect(voteStrokes(dt, { habitId: 'h1' }, TODAY).map((s) => s.date)).toEqual([d(3), d(1), TODAY]);
    expect(voteStrokes(dt, { identityId: 'i2' }, TODAY)).toEqual([{ key: `h2|${d(1)}`, date: d(1) }]);
  });

  it('limits to (today − windowDays, today] when given', () => {
    const dt = data([done('h1', d(27)), done('h1', d(28)), done('h1', TODAY)]);
    expect(voteStrokes(dt, { habitId: 'h1' }, TODAY, 28).map((s) => s.key)).toEqual([`h1|${d(27)}`, `h1|${TODAY}`]);
  });

  it('orders strokes of the same day by loggedAt', () => {
    const a = { ...done('h1', d(1)), loggedAt: `${d(1)}T09:00:00.000Z` };
    const b = { ...done('h2', d(1)), loggedAt: `${d(1)}T07:00:00.000Z` };
    const dt = data([a, b], {
      habits: byId(habit('h1', { identityId: 'i1' }), habit('h2', { identityId: 'i1' })),
    });
    expect(voteStrokes(dt, { identityId: 'i1' }, TODAY).map((s) => s.key)).toEqual([`h2|${d(1)}`, `h1|${d(1)}`]);
  });
});

describe('tallyLayout', () => {
  it('fits 9 groups (45 strokes) in a 218px strip on one row', () => {
    expect(tallyLayout(23, 218, 'strip')).toEqual({ side: 16, pitch: 24, groupsPerRow: 9, rows: 1, visible: 23, hidden: 0 });
    expect(tallyLayout(45, 218, 'strip')).toMatchObject({ visible: 45, hidden: 0, rows: 1 });
    expect(tallyLayout(60, 218, 'strip')).toMatchObject({ visible: 45, hidden: 15, rows: 1 });
  });

  it('allows 3 rows in a block and 8 rows in a field', () => {
    expect(tallyLayout(100, 218, 'block')).toMatchObject({ groupsPerRow: 9, rows: 3, visible: 100, hidden: 0 });
    expect(tallyLayout(200, 218, 'block')).toMatchObject({ visible: 135, hidden: 65 });
    expect(tallyLayout(500, 358, 'field')).toEqual({ side: 24, pitch: 32, groupsPerRow: 11, rows: 8, visible: 440, hidden: 60 });
    expect(tallyLayout(56, 358, 'field')).toMatchObject({ rows: 2, visible: 56, hidden: 0 });
  });

  it('handles zero, tiny widths and bad input', () => {
    expect(tallyLayout(0, 218, 'strip')).toMatchObject({ rows: 0, visible: 0, hidden: 0 });
    expect(tallyLayout(7, 10, 'strip')).toMatchObject({ groupsPerRow: 1, visible: 5, hidden: 2 });
    expect(tallyLayout(-3, 218, 'field')).toMatchObject({ visible: 0, hidden: 0 });
    expect(tallyLayout(Number.NaN, Number.NaN, 'block')).toMatchObject({ groupsPerRow: 1, visible: 0 });
  });
});

describe('strokeJitter', () => {
  it('is FNV-1a 32-bit: low 16 bits drive the angle, high 16 bits the length', () => {
    // FNV-1a("") = 0x811c9dc5, FNV-1a("a") = 0xe40c292c.
    expect(strokeJitter('').angleDeg).toBeCloseTo(-4 + (8 * 0x9dc5) / 0xffff, 10);
    expect(strokeJitter('').lengthScale).toBeCloseTo(0.92 + (0.16 * 0x811c) / 0xffff, 10);
    expect(strokeJitter('a').angleDeg).toBeCloseTo(-4 + (8 * 0x292c) / 0xffff, 10);
    expect(strokeJitter('a').lengthScale).toBeCloseTo(0.92 + (0.16 * 0xe40c) / 0xffff, 10);
  });

  it('is deterministic and stays in range', () => {
    expect(strokeJitter('h1|2026-10-21')).toEqual(strokeJitter('h1|2026-10-21'));
    const angles = new Set<number>();
    for (let i = 0; i < 2000; i++) {
      const j = strokeJitter(`habit-${i}|2026-10-${String((i % 28) + 1).padStart(2, '0')}`);
      expect(j.angleDeg).toBeGreaterThanOrEqual(-4);
      expect(j.angleDeg).toBeLessThanOrEqual(4);
      expect(j.lengthScale).toBeGreaterThanOrEqual(0.92);
      expect(j.lengthScale).toBeLessThanOrEqual(1.08);
      angles.add(Math.round(j.angleDeg));
    }
    expect(angles.size).toBe(9); // every whole degree from −4 to 4 shows up
  });

  it('hashes UTF-8, so Vietnamese seeds work', () => {
    expect(strokeJitter('người đọc sách')).not.toEqual(strokeJitter('nguoi doc sach'));
  });
});

describe('identitySummaries', () => {
  it('lists identities by order with totals, pace and non-retired habits in day order', () => {
    const dt = appData({
      identities: byId(
        identity('i2', { statement: 'giữ sức khỏe', order: 2 }),
        identity('i1', { statement: 'đọc sách', order: 1 }),
        identity('i3', { statement: 'cũ', order: 3, archivedAt: '2026-10-01T00:00:00.000Z' }),
      ),
      entries: byId(entry('e1', { order: 1000 }), entry('e2', { order: 2000 })),
      habits: byId(
        habit('late', { identityId: 'i1', anchor: { type: 'entry', id: 'e2' } }),
        habit('chained', { identityId: 'i1', anchor: { type: 'habit', id: 'early' } }),
        habit('early', { identityId: 'i1', anchor: { type: 'entry', id: 'e1' }, stackOrder: 2 }),
        habit('sibling', { identityId: 'i1', anchor: { type: 'entry', id: 'e1' }, stackOrder: 3 }),
        habit('orphan', { identityId: 'i1', anchor: { type: 'entry', id: 'gone' } }),
        habit('retired', { identityId: 'i3', lifecycle: 'retired' }),
      ),
      checkIns: keyed(done('early', d(1)), done('early', d(10)), done('retired', d(40))),
    });
    const s = identitySummaries(dt, TODAY);
    expect(s.map((x) => x.identity.id)).toEqual(['i1', 'i2', 'i3']);
    expect(s[0]?.habits.map((h) => h.id)).toEqual(['early', 'chained', 'sibling', 'late', 'orphan']);
    expect(s[0]).toMatchObject({ total: 2, p7: 1, p30: 2 });
    expect(s[2]).toMatchObject({ habits: [], total: 1, p7: 0, p30: 0 });
  });

  it('gives the same order and numbers as the recursive walk and the per-identity counts', () => {
    const same = (dt: AppData, today: string, label: string) => {
      expect(ids(habitsInDayOrder(dt)), label).toEqual(ids(oldHabitsInDayOrder(dt)));
      expect(identitySummaries(dt, today), label).toStrictEqual(oldIdentitySummaries(dt, today));
    };
    for (let seed = 1; seed <= 300; seed++) same(randomVotes(seed), TODAY, `seed ${seed}`);
    for (const [name, raw] of Object.entries(fixtures)) {
      const dt = migrate(structuredClone(raw));
      for (const today of ['2026-09-06', '2026-10-15', '2026-10-21']) same(dt, today, `${name} on ${today}`);
    }
    for (const built of ['2026-03-09', '2026-10-22']) {
      const demo = makeDemoData(built, () => `id${(n += 1)}`, T0);
      for (const today of [built, addDays(built, 6), addDays(built, 31)]) same(demo, today, `demo of ${built} on ${today}`);
    }
  });

  it('orders a 20,000-deep chain without recursion, the same as the recursive walk', () => {
    const depth = 20_000;
    const chain = Array.from({ length: depth }, (_, i) =>
      habit(`c${i}`, { anchor: i === 0 ? { type: 'entry', id: 'e1' } : { type: 'habit', id: `c${i - 1}` } }),
    );
    // Listed newest first, so only the walk can put c0 first.
    const dt = data([done('c0', d(1)), done(`c${depth - 1}`, d(2))], { habits: byId(...[...chain].reverse()) });
    const started = performance.now();
    // The recursive walk visits c0, c1, … in order, and overflows the call stack long before this depth.
    expect(ids(habitsInDayOrder(dt))).toEqual(ids(chain));
    const [first] = identitySummaries(dt, TODAY);
    expect(first?.habits).toHaveLength(depth);
    expect(first).toMatchObject({ total: 2, p7: 2, p30: 2 });
    expect(() => weekSummary(dt, reviewWeek(TODAY), TODAY)).not.toThrow();
    // About 2 s alone; the bounds leave room for the whole suite running in parallel.
    expect(performance.now() - started).toBeLessThan(15_000);
  }, 30_000);
});

describe('votesByIdentity', () => {
  it('gives every identity the votes and strokes votes and voteStrokes give it alone', () => {
    let strokes = 0;
    const same = (dt: AppData, today: string, label: string) => {
      const known = new Set([...Object.keys(dt.identities), ...Object.values(dt.habits).map((h) => h.identityId)]);
      for (const windowDays of [1, 7, 30]) {
        const all = votesByIdentity(dt, today, windowDays);
        for (const id of [...known, 'nobody']) {
          const total = votes(dt, id);
          const alone = { total, strokes: voteStrokes(dt, { identityId: id }, today, windowDays) };
          expect(all.get(id) ?? { total: 0, strokes: [] }, `${label}, ${id}, ${windowDays} days`).toStrictEqual(alone);
          // Only an identity with a vote has an entry.
          expect(all.has(id), `${label}, ${id}`).toBe(total > 0);
          strokes += alone.strokes.length;
        }
        expect([...all.keys()].filter((id) => !known.has(id)), label).toEqual([]);
      }
    };
    for (let seed = 1; seed <= 300; seed++) same(randomVotes(seed), TODAY, `seed ${seed}`);
    for (const [name, raw] of Object.entries(fixtures)) {
      const dt = migrate(structuredClone(raw));
      for (const today of ['2026-09-06', '2026-10-15', '2026-10-21']) same(dt, today, `${name} on ${today}`);
    }
    expect(strokes).toBeGreaterThan(4000);
  });
});

let n = 0;
const ids = (hs: readonly Habit[]) => hs.map((h) => h.id);
const fixtures = import.meta.glob('./__fixtures__/*.json', { eager: true, import: 'default' });

/** Up to 40 habits over a few entries and identities, from a seeded LCG: anchors to entries (missing
 *  ones too) and to other habits (itself, loops, missing ones), few stackOrder and createdAt values so
 *  ties are common, some retired, and done, skipped and missed check-ins around today, including ones
 *  of habits that do not exist. */
function randomVotes(seed: number): AppData {
  let s = seed >>> 0;
  const r = () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s / 2 ** 32;
  };
  const pick = <T,>(xs: readonly T[]): T => xs[Math.floor(r() * xs.length)] as T;
  const identityIds = ['i1', 'i2', 'i3'];
  const habitIds = Array.from({ length: Math.floor(r() * 41) }, (_, i) => `h${i}`);
  const habits = habitIds.map((id) => {
    const roll = r();
    return habit(id, {
      identityId: pick([...identityIds, 'gone']),
      anchor:
        roll < 0.4
          ? { type: 'entry', id: pick(['e1', 'e2', 'gone']) }
          : roll < 0.95
            ? { type: 'habit', id: pick(habitIds) }
            : { type: 'habit', id: 'gone' },
      stackOrder: pick([0, 1, 1, 2]),
      createdAt: pick(['2026-01-01T00:00:00.000Z', '2026-01-02T00:00:00.000Z']),
      lifecycle: pick(['active', 'active', 'paused', 'retired'] as const),
    });
  });
  const checkIns = Array.from({ length: Math.floor(r() * 60) }, () => {
    const date = d(Math.floor(r() * 45) - 3);
    const id = pick([...habitIds, 'ghost']);
    const roll = r();
    return roll < 0.7 ? done(id, date) : roll < 0.85 ? skipped(id, date) : missed(id, date);
  });
  return appData({
    identities: byId(
      identity('i1', { order: 2 }),
      identity('i2', { order: 1 }),
      identity('i3', { order: 2, createdAt: '2025-12-01T00:00:00.000Z', archivedAt: T0 }),
    ),
    entries: byId(entry('e1', { order: 1000 }), entry('e2', { order: pick([500, 2000]) })),
    habits: byId(...habits),
    checkIns: keyed(...checkIns),
  });
}

// ---------- the recursive walk and per-identity counts habitsInDayOrder and identitySummaries replaced ----------
// Kept here only, as the reference the new versions must match.

function oldHabitsInDayOrder(dt: AppData): Habit[] {
  const cmp = (a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0);
  const live = Object.values(dt.habits)
    .filter((h) => h.lifecycle !== 'retired')
    .sort((a, b) => a.stackOrder - b.stackOrder || cmp(a.createdAt, b.createdAt) || cmp(a.id, b.id));
  const children = new Map<string, Habit[]>();
  for (const h of live) {
    const k = `${h.anchor.type}:${h.anchor.id}`;
    children.set(k, [...(children.get(k) ?? []), h]);
  }
  const out: Habit[] = [];
  const seen = new Set<string>();
  const visit = (key: string) => {
    for (const h of children.get(key) ?? []) {
      if (seen.has(h.id)) continue;
      seen.add(h.id);
      out.push(h);
      visit(`habit:${h.id}`);
    }
  };
  for (const e of sortedEntries(dt.entries)) visit(`entry:${e.id}`);
  const rest = live.filter((h) => !seen.has(h.id)).sort((a, b) => cmp(a.createdAt, b.createdAt));
  return [...out, ...rest];
}

function oldIdentitySummaries(dt: AppData, today: string): IdentitySummary[] {
  const cmp = (a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0);
  const ordered = oldHabitsInDayOrder(dt);
  return Object.values(dt.identities)
    .sort((a, b) => a.order - b.order || cmp(a.createdAt, b.createdAt) || cmp(a.id, b.id))
    .map((i) => ({
      identity: i,
      habits: ordered.filter((h) => h.identityId === i.id),
      total: votes(dt, i.id),
      p7: pace(dt, i.id, today, 7),
      p30: pace(dt, i.id, today, 30),
    }));
}
