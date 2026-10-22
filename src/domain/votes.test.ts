import { describe, expect, it } from 'vitest';
import { appData, byId, done, entry, habit, identity, keyed, missed, skipped } from './__fixtures__/builders';
import { addDays } from './time';
import type { AppData, CheckIn } from './types';
import { identitySummaries, pace, strokeJitter, tallyLayout, voteStrokes, votes } from './votes';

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
});
