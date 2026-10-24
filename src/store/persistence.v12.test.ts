import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

// v1.2 persistence (SPEC §14.3 "Schema version: bump to 3"): the v2 -> v3 launch migration with its
// premigrate snapshot and baseline run, a v1.1 tab still open that saves over this one, and a demo
// stored by v1.1. Cross-tab traffic is captured as in persistence.v11.test.ts.
const remote = vi.hoisted(() => ({
  handlers: new Set<(rev: number, profile: string) => void>(),
  sent: [] as [number, string][],
}));
vi.mock('../platform/device', async (importOriginal) => {
  const real = await importOriginal<typeof import('../platform/device')>();
  return {
    ...real,
    exportJsonFile: vi.fn(async () => 'downloaded' as const),
    requestPersist: vi.fn(async () => true),
    registerServiceWorker: vi.fn(),
    checkForAppUpdate: vi.fn(),
    broadcastRev: (rev: number, profile: string) => {
      remote.sent.push([rev, profile]);
    },
    onRemoteRev: (cb: (rev: number, profile: string) => void) => {
      remote.handlers.add(cb);
      return () => remote.handlers.delete(cb);
    },
  };
});

import { appData, avoided, byId, done, entry, habit, identity, keyed, plan } from '../domain/__fixtures__/builders';
import { emptyData } from '../domain/empty';
import { BASELINE_RUN_ID } from '../domain/migrations';
import { makeDemoData } from '../domain/seed';
import { SCHEMA_VERSION, type AppData, type CheckIn, type ScorecardRun } from '../domain/types';
import { setFixedNow } from '../platform/clock';
import { memoryKV, type KVStore } from '../platform/kv';
import { useAppStore } from './appStore';
import { flush, initPersistence, stopPersistence, switchProfile } from './persistence';

const NOW = new Date(2026, 9, 22, 7, 40);
const UPDATED = '2026-10-21T14:10:00.000Z';
const REVIEW_WEEK = '2026-10-12';

const RUN: ScorecardRun = {
  id: BASELINE_RUN_ID,
  kind: 'baseline',
  on: '2026-10-01',
  at: '2026-10-01T01:00:00.000Z',
  entries: [
    { id: 'wake', label: 'Thức dậy', rating: '=', role: 'wake' },
    { id: 'e1', label: 'Pha cà phê', rating: '+' },
    { id: 'sleep', label: 'Đi ngủ', rating: '-', role: 'sleep' },
  ],
};

/** Thức dậy, Pha cà phê (e1, anchors h1), Xem YouTube trên sofa '−' (e2, plan p1), Đi ngủ; h1 done
 *  on 20/10 (rated heavy) and 21/10 (rated light, asked by the toast, which marks the day's ask); a
 *  saved review, a baseline run and a dismissed offer. */
function doc(over: Partial<AppData> = {}): AppData {
  const base = appData();
  const light: CheckIn = { ...done('h1', '2026-10-21'), feel: 'light', feelAsked: true } as CheckIn;
  const heavy: CheckIn = { ...done('h1', '2026-10-20'), feel: 'heavy' } as CheckIn;
  return appData({
    rev: 5,
    updatedAt: UPDATED,
    identities: byId(identity('i1', { statement: 'đọc sách' })),
    entries: byId(
      entry('wake', { role: 'wake', label: 'Thức dậy', timeMin: 390, order: 1000, rating: '=' }),
      entry('e1', { label: 'Pha cà phê', timeMin: 420, order: 2000, rating: '+' }),
      entry('e2', { label: 'Xem YouTube trên sofa', timeMin: 1200, order: 3000, rating: '-' }),
      entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1410, order: 1_000_000, rating: '-' }),
    ),
    habits: byId(habit('h1')),
    checkIns: keyed(heavy, light),
    breakPlans: byId(plan('p1', { entryId: 'e2' })),
    weeklyReviews: { [REVIEW_WEEK]: { week: REVIEW_WEEK, at: '2026-10-18T14:00:00.000Z', next: 'Giãn cơ ngay khi thay quần áo' } },
    scorecardRuns: { [RUN.id]: RUN },
    progress: {
      ...base.progress,
      onboardingStep: 'done',
      ratedAt: '2026-10-01T01:00:00.000Z',
      reviewDismissedWeek: REVIEW_WEEK,
      feelAskedOn: '2026-10-21',
    },
    ...over,
  });
}

/** `d` as the v1.1 build stores it: schema 2, without the v1.2 records, which its validator drops. */
function asV2(d: AppData): string {
  const { weeklyReviews: _r, scorecardRuns: _s, ...rest } = d;
  const { reviewDismissedWeek: _w, feelAskedOn: _o, ...progress } = d.progress;
  const checkIns = Object.fromEntries(
    Object.entries(d.checkIns).map(([k, c]) => {
      if (c.status !== 'done') return [k, c];
      const { feel: _f, feelAsked: _a, ...kept } = c;
      return [k, kept];
    }),
  );
  return JSON.stringify({ ...rest, progress, checkIns, schemaVersion: 2 });
}

const state = () => useAppStore.getState();
const stored = async (kv: KVStore, profile = 'real') => JSON.parse((await kv.get(`nep:data:${profile}`)) ?? 'null') as AppData | null;
const deliver = (rev: number, profile = 'real') => remote.handlers.forEach((h) => h(rev, profile));

beforeEach(() => {
  setFixedNow(NOW);
  remote.handlers.clear();
  remote.sent.length = 0;
  useAppStore.setState({
    status: 'loading',
    profile: 'real',
    data: emptyData(new Date(0).toISOString()),
    saveState: 'idle',
    storageKind: 'memory',
    undo: null,
    corruptRaw: undefined,
  });
});

afterEach(() => {
  stopPersistence();
  setFixedNow(null);
});

describe('a v2 document at launch (SPEC §14.3)', () => {
  it('is snapshotted, stored back as schema 3 one rev higher, and heard by a v1.1 tab', async () => {
    const raw = asV2(doc({ rev: 5 }));
    const kv = memoryKV({ 'nep:data:real': raw });
    await initPersistence(kv);
    expect(state().status).toBe('ready');
    expect(state().data.rev).toBe(6);
    expect(await stored(kv)).toMatchObject({ schemaVersion: SCHEMA_VERSION, rev: 6 });
    // The v1.1 tab still holds rev 5: it re-reads, meets schema 3 and goes read-only.
    expect(remote.sent).toEqual([[6, 'real']]);
    const premigrate = await kv.keys('nep:backup:premigrate:');
    expect(premigrate).toHaveLength(1);
    expect(await kv.get(premigrate[0] ?? '')).toBe(raw);
    // Nothing else on screen changes: the day, the habit and the plan are as they were.
    expect(state().data.entries).toEqual(doc().entries);
    expect(state().data.breakPlans).toEqual(doc().breakPlans);
    expect(state().data.weeklyReviews).toEqual({});
  });

  it('gets a baseline run of the day as it was last saved', async () => {
    const kv = memoryKV({ 'nep:data:real': asV2(doc({ rev: 5 })) });
    await initPersistence(kv);
    const baseline = state().data.scorecardRuns[BASELINE_RUN_ID];
    expect(baseline).toMatchObject({ id: BASELINE_RUN_ID, kind: 'baseline', at: UPDATED });
    expect(baseline?.entries.map((e) => e.id)).toEqual(['wake', 'e1', 'e2', 'sleep']);
    expect((await stored(kv))?.scorecardRuns).toEqual(state().data.scorecardRuns);
  });
});

describe('a v1.1 tab left open saves over this one (a race with the migration save)', () => {
  /** Their document at rev 7: e1 renamed, one avoidance logged on p1, and 20/10 unmarked. */
  function theirs(): string {
    const d = doc({ rev: 7 });
    const { 'h1|2026-10-20': _cleared, ...checkIns } = d.checkIns;
    const p1 = d.breakPlans.p1;
    const e1 = d.entries.e1;
    if (!p1 || !e1) throw new Error('fixture');
    return asV2({
      ...d,
      checkIns,
      entries: { ...d.entries, e1: { ...e1, label: 'Rót cà phê' } },
      breakPlans: { p1: { ...p1, events: [avoided('2026-10-21')] } },
    });
  }

  it('adopts their edits and keeps the reviews, runs, dismissal, day of the feel ask and feel this tab holds', async () => {
    const kv = memoryKV({ 'nep:data:real': JSON.stringify(doc({ rev: 6 })) });
    await initPersistence(kv);
    await kv.set('nep:data:real', theirs());
    deliver(7);
    await flush();

    const d = state().data;
    expect(d.rev).toBe(8);
    expect(d.entries.e1?.label).toBe('Rót cà phê');
    // That build knows plans: its avoidance stands.
    expect(d.breakPlans.p1?.events).toEqual([avoided('2026-10-21')]);
    expect(d.weeklyReviews).toEqual(doc().weeklyReviews);
    expect(d.scorecardRuns).toEqual({ [RUN.id]: RUN });
    expect(d.progress.reviewDismissedWeek).toBe(REVIEW_WEEK);
    expect(d.progress.feelAskedOn).toBe('2026-10-21');
    expect(d.checkIns['h1|2026-10-21']).toMatchObject({ status: 'done', feel: 'light', feelAsked: true });
    // A check-in they unmarked does not come back with its feel.
    expect(d.checkIns['h1|2026-10-20']).toBeUndefined();

    const back = await stored(kv);
    expect(back).toMatchObject({ schemaVersion: SCHEMA_VERSION, rev: 8 });
    expect(back?.weeklyReviews).toEqual(d.weeklyReviews);
    expect(back?.scorecardRuns).toEqual(d.scorecardRuns);
    expect(remote.sent.at(-1)).toEqual([8, 'real']);
  });

  it('keeps the migration baseline when this tab held no run', async () => {
    const kv = memoryKV({ 'nep:data:real': JSON.stringify(doc({ rev: 6, scorecardRuns: {} })) });
    await initPersistence(kv);
    await kv.set('nep:data:real', theirs());
    deliver(7);
    await flush();
    expect(state().data.rev).toBe(8);
    expect(state().data.scorecardRuns[BASELINE_RUN_ID]).toMatchObject({ kind: 'baseline', at: UPDATED });
  });

  it('a newer document from another v1.2 tab replaces this one whole', async () => {
    const kv = memoryKV({ 'nep:data:real': JSON.stringify(doc({ rev: 6 })) });
    await initPersistence(kv);
    await kv.set('nep:data:real', JSON.stringify(doc({ rev: 9, weeklyReviews: {}, scorecardRuns: {} })));
    deliver(9);
    await flush();
    expect(state().data.rev).toBe(9);
    expect(state().data.weeklyReviews).toEqual({});
    expect(state().data.scorecardRuns).toEqual({});
  });
});

describe('a launch into a demo stored by v1.1 (nep:profile = demo at upgrade time)', () => {
  /** A demo as makeDemoData builds it, dated the day before. */
  const builtDemo = (): AppData => {
    let k = 0;
    return makeDemoData('2026-10-21', () => `d${++k}`, '2026-10-21T00:40:00.000Z');
  };

  it('rebuilds the demo with the v1.2 sample data and migrates the real document behind it', async () => {
    const realRaw = asV2(doc({ rev: 3 }));
    const kv = memoryKV({
      'nep:data:real': realRaw,
      'nep:data:demo': asV2({ ...builtDemo(), rev: 40 }),
      'nep:profile': 'demo',
    });
    await initPersistence(kv);
    expect(state().profile).toBe('demo');
    // Rebuilt for today, not migrated: it carries what makeDemoData builds now.
    let k = 0;
    const fresh = makeDemoData('2026-10-22', () => `f${++k}`, NOW.toISOString());
    expect(state().data.schemaVersion).toBe(SCHEMA_VERSION);
    expect(Object.keys(state().data.scorecardRuns)).toHaveLength(Object.keys(fresh.scorecardRuns).length);
    expect(Object.keys(state().data.weeklyReviews)).toEqual(Object.keys(fresh.weeklyReviews));
    // Each document goes back above the rev a v1.1 tab may still hold for it.
    expect(state().data.rev).toBe(41);
    expect(await stored(kv)).toMatchObject({ schemaVersion: SCHEMA_VERSION, rev: 4 });
    expect(remote.sent).toEqual([
      [4, 'real'],
      [41, 'demo'],
    ]);
    const premigrate = await kv.keys('nep:backup:premigrate:');
    expect(premigrate).toHaveLength(1);
    expect(await kv.get(premigrate[0] ?? '')).toBe(realRaw);

    await switchProfile('real');
    expect(state().data.entries.e1?.label).toBe('Pha cà phê');
    expect(state().data.rev).toBe(4);
    expect(await kv.keys('nep:backup:premigrate:')).toHaveLength(1);
  });
});
