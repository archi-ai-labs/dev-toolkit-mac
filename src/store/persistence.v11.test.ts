import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

// v1.1 persistence (SPEC §13.2, §13.3, §13.8): the in-memory plan draft across document changes, the
// v1 -> v2 migration seen from a v1.0 tab still open, and a demo stored by v1.0. Cross-tab traffic is
// captured: `sent` is what this tab announces, `deliver` plays another tab's announcement.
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

import { appData, byId, entry, identity, plan } from '../domain/__fixtures__/builders';
import { emptyData } from '../domain/empty';
import { makeDemoData } from '../domain/seed';
import { SCHEMA_VERSION, type AppData } from '../domain/types';
import { setFixedNow } from '../platform/clock';
import { memoryKV, type KVStore } from '../platform/kv';
import { useAppStore } from './appStore';
import { patchBreakDraft, startBreakDraft, useBreakDraftStore } from './breakDraftStore';
import { useDraftStore } from './draftStore';
import { flush, initPersistence, replaceAll, stopPersistence, switchProfile, wipeAll } from './persistence';

const NOW = new Date(2026, 9, 22, 7, 40);
const PHONE = 'Lướt điện thoại trên giường';
const VIDEO = 'Xem YouTube trên sofa';

/** Thức dậy, PHONE '−' (e1), VIDEO '−' (e2), Đi ngủ. */
function doc(over: Partial<AppData> = {}): AppData {
  const base = appData();
  return appData({
    rev: 5,
    identities: byId(identity('i1', { statement: 'giữ sức khỏe' })),
    entries: byId(
      entry('wake', { role: 'wake', label: 'Thức dậy', timeMin: 390, order: 1000, rating: '=' }),
      entry('e1', { label: PHONE, timeMin: 392, order: 2000, rating: '-' }),
      entry('e2', { label: VIDEO, timeMin: 1200, order: 3000, rating: '-' }),
      entry('sleep', { role: 'sleep', label: 'Đi ngủ', timeMin: 1410, order: 1_000_000, rating: '-' }),
    ),
    progress: { ...base.progress, onboardingStep: 'done', ratedAt: '2026-10-01T00:00:00.000Z' },
    ...over,
  });
}

/** `d` as the v1.0 build stores it: schema 1, with no breakPlans key. */
function asV1(d: AppData): string {
  const { breakPlans: _none, ...rest } = d;
  return JSON.stringify({ ...rest, schemaVersion: 1 });
}

/** A demo as makeDemoData builds it (its two plans included), dated the day before. */
const builtDemo = (): AppData => {
  let k = 0;
  return makeDemoData('2026-10-21', () => `d${++k}`, '2026-10-21T00:40:00.000Z');
};

const state = () => useAppStore.getState();
const planDraft = () => useBreakDraftStore.getState().draft;
const stored = async (kv: KVStore, profile = 'real') => JSON.parse((await kv.get(`nep:data:${profile}`)) ?? 'null') as AppData | null;
const deliver = (rev: number, profile = 'real') => remote.handlers.forEach((h) => h(rev, profile));

/** A plan draft with typed content, partner name included, left in memory the way "Quay lại" from
 *  step 1 leaves it. */
function leavePlanDraft(entryId: string): void {
  startBreakDraft(entryId);
  patchBreakDraft({ hide: ['Chuyển cục sạc ra khỏi phòng ngủ'], unsatisfying: { partner: 'Lan' } });
  expect(planDraft()?.entryId).toBe(entryId);
}

async function boot(data: AppData = doc()): Promise<KVStore> {
  const kv = memoryKV({ 'nep:data:real': JSON.stringify(data) });
  await initPersistence(kv);
  expect(state().status).toBe('ready');
  return kv;
}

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
  useDraftStore.setState({ draft: null, stash: null });
  useBreakDraftStore.setState({ draft: null });
});

afterEach(() => {
  stopPersistence();
  setFixedNow(null);
});

describe('the plan draft belongs to the document it was made on', () => {
  it('is dropped by a switch to the demo, and by the switch back', async () => {
    await boot();
    leavePlanDraft('e1');
    await switchProfile('demo');
    expect(planDraft()).toBeNull();
    const demoEntry = Object.values(state().data.entries).find((e) => e.rating === '-' && !e.role);
    if (!demoEntry) throw new Error('the demo has no − entry');
    leavePlanDraft(demoEntry.id);
    await switchProfile('real');
    expect(planDraft()).toBeNull();
  });

  it('is dropped by an import', async () => {
    await boot();
    leavePlanDraft('e1');
    await replaceAll(doc({ rev: 1 }));
    expect(planDraft()).toBeNull();
  });

  it('is dropped by "Xóa toàn bộ"', async () => {
    await boot();
    leavePlanDraft('e1');
    await wipeAll();
    expect(planDraft()).toBeNull();
  });

  it('is dropped when another tab stored a newer schema and this one goes read-only', async () => {
    const kv = await boot();
    leavePlanDraft('e1');
    await kv.set('nep:data:real', JSON.stringify({ ...doc({ rev: 6 }), schemaVersion: SCHEMA_VERSION + 1 }));
    deliver(6);
    await flush();
    expect(state().status).toBe('readOnly');
    expect(planDraft()).toBeNull();
  });

  it('is kept when this tab adopts the same document saved newer by another tab', async () => {
    const kv = await boot();
    leavePlanDraft('e1');
    await kv.set('nep:data:real', JSON.stringify(doc({ rev: 9 })));
    deliver(9);
    await flush();
    expect(state().data.rev).toBe(9);
    expect(planDraft()?.unsatisfying).toEqual({ partner: 'Lan' });
  });
});

describe('a v1.0 tab left open (SPEC §13.3: it goes read-only after the v1.1 tab saves)', () => {
  it('hears the launch migration as a rev above its own', async () => {
    const kv = memoryKV({ 'nep:data:real': asV1(doc({ rev: 5 })) });
    await initPersistence(kv);
    expect(state().data.rev).toBe(6);
    expect(await stored(kv)).toMatchObject({ schemaVersion: SCHEMA_VERSION, rev: 6 });
    // The v1.0 tab still holds rev 5: it re-reads, meets schema 2 and goes read-only.
    expect(remote.sent).toEqual([[6, 'real']]);
  });

  it('saving over this tab keeps the plans in memory, and the document goes back as the current schema one rev higher', async () => {
    const plans = byId(plan('p1', { entryId: 'e1' }));
    const kv = await boot(doc({ rev: 6, breakPlans: plans }));
    // The v1.0 tab, still writable after a race with the migration save, renames e2 at rev 7.
    const theirs = doc({ rev: 7 });
    const e2 = theirs.entries.e2;
    if (!e2) throw new Error('no e2');
    await kv.set('nep:data:real', asV1({ ...theirs, entries: { ...theirs.entries, e2: { ...e2, label: 'Xem YouTube' } } }));
    deliver(7);
    await flush();
    expect(state().data.entries.e2?.label).toBe('Xem YouTube');
    expect(state().data.rev).toBe(8);
    expect(state().data.breakPlans).toEqual(plans);
    const back = await stored(kv);
    expect(back).toMatchObject({ schemaVersion: SCHEMA_VERSION, rev: 8 });
    expect(back?.breakPlans).toEqual(plans);
    expect(remote.sent.at(-1)).toEqual([8, 'real']);
  });

  it('a kept plan ends on an entry that tab archived, and goes with an entry its document lacks', async () => {
    const kv = await boot(doc({ rev: 6, breakPlans: byId(plan('p1', { entryId: 'e1' }), plan('p2', { entryId: 'e2' })) }));
    const theirs = doc({ rev: 7 });
    const { e1, e2: _gone, ...others } = theirs.entries;
    if (!e1) throw new Error('no e1');
    const archivedAt = '2026-10-22T00:30:00.000Z';
    await kv.set('nep:data:real', asV1({ ...theirs, entries: { ...others, e1: { ...e1, archivedAt } } }));
    deliver(7);
    await flush();
    expect(Object.keys(state().data.breakPlans)).toEqual(['p1']);
    expect(state().data.breakPlans.p1).toMatchObject({ status: 'ended' });
    expect(state().data.breakPlans.p1?.reviewOn).toBeUndefined();
    expect((await stored(kv))?.breakPlans).toEqual(state().data.breakPlans);
  });
});

describe('a launch into a demo stored by v1.0 (nep:profile = demo at upgrade time)', () => {
  it('rebuilds the demo with its plans and migrates the real document, keeping its premigrate copy', async () => {
    const { breakPlans: _plans, ...v1Demo } = { ...builtDemo(), rev: 40 };
    const realRaw = asV1(doc({ rev: 3 }));
    const kv = memoryKV({
      'nep:data:real': realRaw,
      'nep:data:demo': JSON.stringify({ ...v1Demo, schemaVersion: 1 }),
      'nep:profile': 'demo',
    });
    await initPersistence(kv);
    expect(state().profile).toBe('demo');
    expect(Object.keys(state().data.breakPlans)).toHaveLength(2);
    // Each document goes back above the rev a v1.0 tab may still hold for it.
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
    expect(state().data.entries.e1?.label).toBe(PHONE);
    expect(state().data.rev).toBe(4);
    expect(await kv.keys('nep:backup:premigrate:')).toHaveLength(1);
  });

  it('keeps a current demo, and still migrates the real document behind it', async () => {
    const demo = builtDemo();
    const kv = memoryKV({
      'nep:data:real': asV1(doc({ rev: 3 })),
      'nep:data:demo': JSON.stringify(demo),
      'nep:profile': 'demo',
    });
    await initPersistence(kv);
    expect(state().data).toEqual(demo);
    expect(await stored(kv)).toMatchObject({ schemaVersion: SCHEMA_VERSION, rev: 4 });
    expect(remote.sent).toEqual([[4, 'real']]);
    expect(await kv.keys('nep:backup:premigrate:')).toHaveLength(1);
  });
});
