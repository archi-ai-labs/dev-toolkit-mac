import { renderHook } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

// Browser-only effects (share sheet, persist prompt, service worker) are observed, not performed.
vi.mock('../platform/device', async (importOriginal) => {
  const real = await importOriginal<typeof import('../platform/device')>();
  return {
    ...real,
    exportJsonFile: vi.fn(async () => 'downloaded' as const),
    requestPersist: vi.fn(async () => true),
    registerServiceWorker: vi.fn(),
    checkForAppUpdate: vi.fn(),
  };
});

// Fault injection for the demo builder; otherwise the real seed runs.
const seedControl = vi.hoisted(() => ({ fail: false }));
vi.mock('../domain/seed', async (importOriginal) => {
  const real = await importOriginal<typeof import('../domain/seed')>();
  return {
    ...real,
    makeDemoData: (...args: Parameters<typeof real.makeDemoData>) => {
      if (seedControl.fail) throw new Error('seed failed');
      return real.makeDemoData(...args);
    },
  };
});

import { emptyData } from '../domain/empty';
import { SCHEMA_VERSION, type AppData, type HabitDraft } from '../domain/types';
import { parseBackup } from '../domain/validation';
import { setFixedNow } from '../platform/clock';
import * as device from '../platform/device';
import { memoryKV, type KVStore } from '../platform/kv';
import { useAppStore } from './appStore';
import { clearDraft, useDraftStore } from './draftStore';
import {
  downloadRaw,
  exportBackup,
  flush,
  initPersistence,
  listSnapshots,
  replaceAll,
  retryLoad,
  startFresh,
  stopPersistence,
  switchProfile,
  useReadOnlyReason,
  wipeAll,
} from './persistence';
import { dismissToast, showToast, useUIStore } from './uiStore';

const NOW = new Date('2026-10-22T07:30:00+07:00');
const NOW_ISO = NOW.toISOString();
const CREATED = '2026-10-01T01:00:00.000Z';

function doc(patch: Partial<AppData> = {}): AppData {
  const base = emptyData(CREATED);
  return {
    ...base,
    rev: 5,
    progress: { ...base.progress, onboardingStep: 'done', ratedAt: CREATED },
    identities: {
      i1: { id: 'i1', statement: 'đọc sách', order: 1000, createdAt: CREATED, updatedAt: CREATED },
    },
    ...patch,
  };
}

const DRAFT: HabitDraft = { mode: 'create', laws: {}, dismissed: [], startedAt: NOW_ISO, behavior: 'Đọc sách 20 phút' };

type SpyKV = KVStore & {
  get: ReturnType<typeof vi.fn<KVStore['get']>>;
  set: ReturnType<typeof vi.fn<KVStore['set']>>;
  del: ReturnType<typeof vi.fn<KVStore['del']>>;
  keys: ReturnType<typeof vi.fn<KVStore['keys']>>;
  raw: KVStore;
};

function spyKV(initial: Record<string, string> = {}, kind: KVStore['kind'] = 'memory'): SpyKV {
  const raw = memoryKV(initial);
  return {
    kind,
    raw,
    get: vi.fn((k: string) => raw.get(k)),
    set: vi.fn((k: string, v: string) => raw.set(k, v)),
    del: vi.fn((k: string) => raw.del(k)),
    keys: vi.fn((p: string) => raw.keys(p)),
  };
}

const json = (d: unknown) => JSON.stringify(d);
const state = () => useAppStore.getState();
const writesTo = (kv: SpyKV, key: string) => kv.set.mock.calls.filter(([k]) => k === key).length;
const storedDoc = async (kv: SpyKV, profile = 'real') => {
  const raw = await kv.raw.get(`nep:data:${profile}`);
  return raw === undefined ? undefined : (JSON.parse(raw) as AppData);
};

/** What apply() does to the store, without depending on a particular command. */
function change(mutate: (d: AppData) => AppData = (d) => d): void {
  const s = state();
  useAppStore.setState({ data: { ...mutate(s.data), rev: s.data.rev + 1 } });
}

/** A mutation for change(): renames identity i1. */
const rename =
  (statement: string) =>
  (d: AppData): AppData => {
    const i1 = d.identities.i1;
    if (!i1) throw new Error('no i1');
    return { ...d, identities: { ...d.identities, i1: { ...i1, statement } } };
  };

/** Makes every write to `key` (or to keys with that prefix) fail. */
function failWrites(kv: SpyKV, match: (key: string) => boolean): void {
  kv.set.mockImplementation(async (k, v) => {
    if (match(k)) throw new DOMException('quota', 'QuotaExceededError');
    await kv.raw.set(k, v);
  });
}
const healWrites = (kv: SpyKV) => kv.set.mockImplementation((k, v) => kv.raw.set(k, v));
const lastExportBody = () => vi.mocked(device.exportJsonFile).mock.calls.at(-1)?.[1] ?? '';

const useFakeTimers = () => vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
const advance = (ms: number) => vi.advanceTimersByTimeAsync(ms);

async function until(cond: () => boolean | Promise<boolean>, ms = 2000): Promise<void> {
  const start = Date.now();
  while (!(await cond())) {
    if (Date.now() - start > ms) throw new Error('timed out waiting');
    await new Promise((r) => setTimeout(r, 5));
  }
}

beforeEach(() => {
  vi.clearAllMocks();
  seedControl.fail = false;
  setFixedNow(NOW);
  useAppStore.setState({
    status: 'loading',
    profile: 'real',
    data: emptyData(new Date(0).toISOString()),
    saveState: 'idle',
    storageKind: 'memory',
    undo: null,
    corruptRaw: undefined,
  });
  useDraftStore.setState({ draft: null });
  useUIStore.setState({ toast: null, updateReady: null });
});

afterEach(() => {
  stopPersistence();
  setFixedNow(null);
  vi.useRealTimers();
  window.location.hash = '';
});

describe('hydrate', () => {
  it('starts a fresh document on first run and stores it', async () => {
    const kv = spyKV({}, 'indexeddb');
    await initPersistence(kv);
    expect(state().status).toBe('ready');
    expect(state().profile).toBe('real');
    expect(state().storageKind).toBe('indexeddb');
    expect(state().data.progress.onboardingStep).toBe('welcome');
    expect((await storedDoc(kv))?.createdAt).toBe(NOW_ISO);
  });

  it('loads the stored document and draft without writing anything back', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc()), 'nep:draft': json(DRAFT) });
    await initPersistence(kv);
    expect(state().status).toBe('ready');
    expect(state().data.rev).toBe(5);
    expect(state().data.identities.i1?.statement).toBe('đọc sách');
    expect(useDraftStore.getState().draft).toEqual(DRAFT);
    expect(kv.set).not.toHaveBeenCalled();
  });

  it('drops a malformed draft', async () => {
    const kv = spyKV({ 'nep:draft': '{"mode":"later"}' });
    await initPersistence(kv);
    expect(useDraftStore.getState().draft).toBeNull();
    expect(await kv.raw.get('nep:draft')).toBeUndefined();
  });

  it('enters recovery on unreadable JSON, keeps the raw value and a corrupt snapshot', async () => {
    const raw = '{"schemaVersion":1,"rev":';
    const kv = spyKV({ 'nep:data:real': raw, 'nep:draft': json(DRAFT) });
    await initPersistence(kv);
    expect(state().status).toBe('recovery');
    expect(state().corruptRaw).toBe(raw);
    expect(useDraftStore.getState().draft).toBeNull();
    const snaps = await kv.raw.keys('nep:backup:corrupt:');
    expect(snaps).toEqual([`nep:backup:corrupt:${NOW_ISO}`]);
    expect(await kv.raw.get(snaps[0] ?? '')).toBe(raw);
  });

  it('enters recovery when the document has the wrong shape', async () => {
    const raw = json({ schemaVersion: 1, rev: 'x' });
    const kv = spyKV({ 'nep:data:real': raw });
    await initPersistence(kv);
    expect(state().status).toBe('recovery');
    expect(state().corruptRaw).toBe(raw);
  });

  it('never overwrites a document it could not read', async () => {
    useFakeTimers();
    const raw = 'not json';
    const kv = spyKV({ 'nep:data:real': raw });
    await initPersistence(kv);
    change();
    useDraftStore.setState({ draft: DRAFT });
    await advance(10_000);
    await flush();
    expect(await kv.raw.get('nep:data:real')).toBe(raw);
    expect(await kv.raw.get('nep:draft')).toBeUndefined();
  });

  it('goes read-only for a newer schema and blocks every write', async () => {
    useFakeTimers();
    const raw = json({ ...doc(), schemaVersion: SCHEMA_VERSION + 1 });
    const kv = spyKV({ 'nep:data:real': raw });
    await initPersistence(kv);
    expect(state().status).toBe('readOnly');
    expect(device.checkForAppUpdate).toHaveBeenCalled();
    change();
    await advance(1000);
    await flush();
    await expect(replaceAll(doc())).rejects.toThrow();
    await expect(wipeAll()).rejects.toThrow();
    await expect(switchProfile('demo')).rejects.toThrow();
    expect(await kv.raw.get('nep:data:real')).toBe(raw);
  });

  it('snapshots an older document before migrating it, then saves the migrated one', async () => {
    // A real v1 document: no breakPlans, and the reserved ScorecardEntry.breakPlanId (SPEC §13.3).
    const { breakPlans: _none, ...v2 } = doc();
    const raw = json({ ...v2, schemaVersion: 1 });
    const kv = spyKV({ 'nep:data:real': raw });
    await initPersistence(kv);
    expect(state().status).toBe('ready');
    expect(state().data.schemaVersion).toBe(SCHEMA_VERSION);
    expect(state().data.breakPlans).toEqual({});
    expect(await kv.raw.get(`nep:backup:premigrate:${NOW_ISO}`)).toBe(raw);
    expect((await storedDoc(kv))?.schemaVersion).toBe(SCHEMA_VERSION);
  });

  it('rebuilds a missing demo document for the stored demo profile', async () => {
    const kv = spyKV({ 'nep:profile': 'demo' });
    await initPersistence(kv);
    expect(state().status).toBe('ready');
    expect(state().profile).toBe('demo');
    expect(state().data.progress.onboardingStep).toBe('done');
    expect(await storedDoc(kv, 'demo')).toBeDefined();
    expect(await kv.raw.get('nep:data:real')).toBeUndefined();
  });
});

describe('hydrate failures', () => {
  it('falls back to the real profile when the demo cannot be built', async () => {
    seedControl.fail = true;
    const kv = spyKV({ 'nep:profile': 'demo', 'nep:data:real': json(doc()) });
    await initPersistence(kv);
    expect(state().status).toBe('ready');
    expect(state().profile).toBe('real');
    expect(state().data.rev).toBe(5);
    expect(await kv.raw.get('nep:profile')).toBe('real');
  });

  it('tries a failed read again before showing recovery', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc({ rev: 9 })) });
    let failures = 1;
    kv.get.mockImplementation(async (k) => {
      if (k === 'nep:data:real' && failures-- > 0) throw new Error('io');
      return kv.raw.get(k);
    });
    await initPersistence(kv);
    expect(state().status).toBe('ready');
    expect(state().data.rev).toBe(9);
  });

  it('shows recovery while reads keep failing; "Bắt đầu lại" then refuses, and adopts the document once it reads', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc({ rev: 9 })) });
    let failing = true;
    kv.get.mockImplementation(async (k) => {
      if (k === 'nep:data:real' && failing) throw new Error('io');
      return kv.raw.get(k);
    });
    await initPersistence(kv);
    expect(state().status).toBe('recovery');
    expect(state().corruptRaw).toBeUndefined();
    // An unreadable value is not an absent one: nothing is overwritten.
    await expect(startFresh()).rejects.toThrow();
    expect(state().status).toBe('recovery');
    expect((await storedDoc(kv))?.rev).toBe(9);

    failing = false;
    await startFresh();
    expect(state().status).toBe('ready');
    expect(state().data.rev).toBe(9);
    expect(state().data.identities.i1?.statement).toBe('đọc sách');
    expect((await storedDoc(kv))?.rev).toBe(9);
    expect(await kv.raw.keys('nep:backup:')).toEqual([]);
  });

  it('"Tải dữ liệu gốc" from that screen saves a readable document as a backup', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc({ rev: 9 })) });
    let failing = true;
    kv.get.mockImplementation(async (k) => {
      if (k === 'nep:data:real' && failing) throw new Error('io');
      return kv.raw.get(k);
    });
    await initPersistence(kv);
    expect(state().status).toBe('recovery');
    failing = false;
    expect(await downloadRaw()).toBe(true);
    expect(parseBackup(lastExportBody())).toMatchObject({ ok: true, data: { rev: 9 } });
  });

  it('"Thử lại" loads the document once storage answers', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc({ rev: 9 })) });
    let failing = true;
    kv.get.mockImplementation(async (k) => {
      if (k === 'nep:data:real' && failing) throw new Error('io');
      return kv.raw.get(k);
    });
    await initPersistence(kv);
    expect(state().status).toBe('recovery');
    failing = false;
    await retryLoad();
    expect(state().status).toBe('ready');
    expect(state().data.rev).toBe(9);
  });
});

describe('an empty fallback store where IndexedDB held the data', () => {
  afterEach(() => localStorage.removeItem('nep:kv'));

  it.each(['localstorage', 'memory'] as const)('opens recovery, not onboarding, on %s', async (kind) => {
    localStorage.setItem('nep:kv', 'indexeddb');
    const kv = spyKV({}, kind);
    await initPersistence(kv);
    expect(state().status).toBe('recovery');
    expect(state().storageKind).toBe(kind);
    expect(state().corruptRaw).toBeUndefined();
    // Nothing goes into the fallback store, so it never becomes a second, diverging copy.
    expect(kv.set).not.toHaveBeenCalled();
  });

  it('loads a fallback store that holds its own document', async () => {
    localStorage.setItem('nep:kv', 'indexeddb');
    await initPersistence(spyKV({ 'nep:data:real': json(doc()) }, 'localstorage'));
    expect(state().status).toBe('ready');
    expect(state().data.identities.i1?.statement).toBe('đọc sách');
  });

  it('is a first run without the marker, and on IndexedDB itself', async () => {
    await initPersistence(spyKV({}, 'localstorage'));
    expect(state().status).toBe('ready');
    expect(state().data.progress.onboardingStep).toBe('welcome');
    localStorage.setItem('nep:kv', 'indexeddb');
    await initPersistence(spyKV({}, 'indexeddb'));
    expect(state().status).toBe('ready');
    expect(state().data.progress.onboardingStep).toBe('welcome');
  });

  it('"Thử lại" opens storage again and leaves recovery once the document is there', async () => {
    localStorage.setItem('nep:kv', 'indexeddb');
    const kv = spyKV({}, 'localstorage');
    await initPersistence(kv);
    await kv.raw.set('nep:data:real', json(doc()));
    await retryLoad();
    expect(state().status).toBe('ready');
    expect(state().data.identities.i1?.statement).toBe('đọc sách');
  });

  it('"Bắt đầu lại" there starts a document in the fallback store', async () => {
    localStorage.setItem('nep:kv', 'indexeddb');
    const kv = spyKV({}, 'localstorage');
    await initPersistence(kv);
    await startFresh();
    expect(state().status).toBe('ready');
    expect((await storedDoc(kv))?.progress.onboardingStep).toBe('welcome');
  });
});

describe('a localStorage session whose data another tab moved into IndexedDB', () => {
  afterEach(() => localStorage.clear());

  const reason = () => renderHook(() => useReadOnlyReason()).result.current;
  /** What another tab's change to localStorage fires in this one. */
  const storageEvent = (key: string | null) =>
    window.dispatchEvent(new StorageEvent('storage', { key, storageArea: localStorage }));

  it('stops saving at the next save once another tab opened IndexedDB, and says the data moved', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc({ rev: 5 })) }, 'localstorage');
    await initPersistence(kv);
    kv.set.mockClear();
    localStorage.setItem('nep:kv', 'indexeddb');
    change(rename('chạy bộ'));
    useDraftStore.setState({ draft: DRAFT });
    await flush();
    expect(state().status).toBe('readOnly');
    expect(reason()).toBe('moved');
    expect(device.checkForAppUpdate).not.toHaveBeenCalled();
    expect(kv.set).not.toHaveBeenCalled();
    await expect(replaceAll(doc({ rev: 1 }))).rejects.toThrow();
    await expect(wipeAll()).rejects.toThrow();
    await expect(switchProfile('demo')).rejects.toThrow();
    expect(kv.set).not.toHaveBeenCalled();
    expect((await storedDoc(kv))?.identities.i1?.statement).toBe('đọc sách');
  });

  it('hears it from the storage event, before any edit', async () => {
    useFakeTimers();
    const kv = spyKV({ 'nep:data:real': json(doc({ rev: 5 })) }, 'localstorage');
    await initPersistence(kv);
    kv.set.mockClear();
    localStorage.setItem('nep:kv', 'indexeddb');
    storageEvent('nep:kv');
    await advance(0);
    expect(state().status).toBe('readOnly');
    change();
    await advance(10_000);
    expect(kv.set).not.toHaveBeenCalled();
  });

  it('tells by the document leaving localStorage when the marker was already set at launch', async () => {
    localStorage.setItem('nep:kv', 'indexeddb');
    const kv = spyKV({ 'nep:data:real': json(doc({ rev: 5 })) }, 'localstorage');
    await initPersistence(kv);
    expect(state().status).toBe('ready');
    // The adopting tab's clearLegacyLocal.
    await kv.raw.del('nep:data:real');
    storageEvent('nep:data:real');
    await until(() => state().status === 'readOnly');
    expect(reason()).toBe('moved');
    change();
    await flush();
    expect(await kv.raw.get('nep:data:real')).toBeUndefined();
  });

  it('tells by the document leaving localStorage at the next save, without the event', async () => {
    localStorage.setItem('nep:kv', 'indexeddb');
    const kv = spyKV({ 'nep:data:real': json(doc({ rev: 5 })) }, 'localstorage');
    await initPersistence(kv);
    await kv.raw.del('nep:data:real');
    change();
    await flush();
    expect(state().status).toBe('readOnly');
    expect(await kv.raw.get('nep:data:real')).toBeUndefined();
  });

  it('keeps saving while its data stays: a marker set at launch, other keys changing', async () => {
    localStorage.setItem('nep:kv', 'indexeddb');
    const kv = spyKV({ 'nep:data:real': json(doc({ rev: 5 })) }, 'localstorage');
    await initPersistence(kv);
    localStorage.setItem('nep:theme', 'dark');
    storageEvent('nep:theme');
    storageEvent('nep:kv');
    change(rename('chạy bộ'));
    await flush();
    expect(state().status).toBe('ready');
    expect((await storedDoc(kv))?.identities.i1?.statement).toBe('chạy bộ');
  });

  it('a first run on localStorage stops too, once IndexedDB opened elsewhere', async () => {
    const kv = spyKV({}, 'localstorage');
    await initPersistence(kv);
    expect(state().data.progress.onboardingStep).toBe('welcome');
    localStorage.setItem('nep:kv', 'indexeddb');
    change();
    await flush();
    expect(state().status).toBe('readOnly');
    expect((await storedDoc(kv))?.rev).toBe(0);
  });

  it('never applies to a session on IndexedDB', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc({ rev: 5 })) }, 'indexeddb');
    await initPersistence(kv);
    localStorage.setItem('nep:kv', 'indexeddb');
    storageEvent('nep:kv');
    storageEvent(null);
    change(rename('chạy bộ'));
    await flush();
    expect(state().status).toBe('ready');
    expect((await storedDoc(kv))?.identities.i1?.statement).toBe('chạy bộ');
  });

  it('a newer schema still says a new version came', async () => {
    const kv = spyKV({ 'nep:data:real': json({ ...doc(), schemaVersion: SCHEMA_VERSION + 1 }) }, 'localstorage');
    await initPersistence(kv);
    expect(state().status).toBe('readOnly');
    expect(reason()).toBe('newer');
  });
});

describe('autosave', () => {
  it('writes once, 300 ms after the last change of a burst', async () => {
    useFakeTimers();
    const kv = spyKV();
    await initPersistence(kv);
    kv.set.mockClear();
    change();
    await advance(100);
    change();
    await advance(100);
    change();
    await advance(299);
    expect(writesTo(kv, 'nep:data:real')).toBe(0);
    await advance(1);
    expect(writesTo(kv, 'nep:data:real')).toBe(1);
    expect((await storedDoc(kv))?.rev).toBe(3);
    expect(state().saveState).toBe('idle');
  });

  it('shows saving while the write is in flight', async () => {
    useFakeTimers();
    const kv = spyKV();
    await initPersistence(kv);
    let release: () => void = () => {};
    kv.set.mockImplementationOnce(
      (k, v) =>
        new Promise<void>((resolve) => {
          release = () => void kv.raw.set(k, v).then(resolve);
        }),
    );
    change();
    await advance(300);
    expect(state().saveState).toBe('saving');
    release();
    await advance(0);
    expect(state().saveState).toBe('idle');
  });

  it('keeps the change in memory on a failed write and retries on the next change', async () => {
    useFakeTimers();
    const kv = spyKV();
    await initPersistence(kv);
    kv.set.mockRejectedValueOnce(new DOMException('quota', 'QuotaExceededError'));
    change((d) => ({ ...d, progress: { ...d.progress, onboardingStep: 'list' } }));
    await advance(300);
    expect(state().saveState).toBe('error');
    expect(state().data.progress.onboardingStep).toBe('list');
    expect((await storedDoc(kv))?.rev).toBe(0);
    change();
    await advance(300);
    expect(state().saveState).toBe('idle');
    expect((await storedDoc(kv))?.rev).toBe(2);
  });

  it('retries a failed write on its own with backoff', async () => {
    useFakeTimers();
    const kv = spyKV();
    await initPersistence(kv);
    kv.set.mockRejectedValueOnce(new Error('io')).mockRejectedValueOnce(new Error('io'));
    change();
    await advance(300);
    expect(state().saveState).toBe('error');
    await advance(5_000); // first retry fails too; the next waits twice as long
    expect(state().saveState).toBe('error');
    await advance(9_999);
    expect(state().saveState).toBe('error');
    await advance(1);
    expect(state().saveState).toBe('idle');
    expect((await storedDoc(kv))?.rev).toBe(1);
  });

  it('flush writes pending changes immediately', async () => {
    useFakeTimers();
    const kv = spyKV();
    await initPersistence(kv);
    change();
    await flush();
    expect((await storedDoc(kv))?.rev).toBe(1);
  });

  it('flushes when the page is hidden', async () => {
    useFakeTimers();
    const kv = spyKV();
    await initPersistence(kv);
    change();
    useDraftStore.setState({ draft: DRAFT });
    window.dispatchEvent(new Event('pagehide'));
    await advance(0);
    expect((await storedDoc(kv))?.rev).toBe(1);
    expect(await kv.raw.get('nep:draft')).toBe(json(DRAFT));
  });

  it('stops writing after stopPersistence', async () => {
    useFakeTimers();
    const kv = spyKV();
    await initPersistence(kv);
    stopPersistence();
    change();
    await advance(1000);
    expect((await storedDoc(kv))?.rev).toBe(0);
  });
});

describe('draft', () => {
  const REANCHOR: HabitDraft = {
    mode: 'reanchor',
    reanchorHabitId: 'h1',
    twoMinute: 'Mở sách, đọc 1 trang',
    laws: {},
    dismissed: [],
    startedAt: NOW_ISO,
  };

  it('is saved under nep:draft on change and removed when cleared', async () => {
    useFakeTimers();
    const kv = spyKV();
    await initPersistence(kv);
    useDraftStore.setState({ draft: DRAFT });
    await advance(300);
    expect(await kv.raw.get('nep:draft')).toBe(json(DRAFT));
    clearDraft();
    await advance(300);
    expect(await kv.raw.get('nep:draft')).toBeUndefined();
  });

  it('is hydrated into the active slot with nothing stashed', async () => {
    useDraftStore.setState({ draft: null, stash: REANCHOR });
    await initPersistence(spyKV({ 'nep:data:real': json(doc()), 'nep:draft': json(DRAFT) }));
    expect(useDraftStore.getState()).toEqual({ draft: DRAFT, stash: null });
  });

  it('a re-anchor session never reaches nep:draft; the create draft it set aside stays stored', async () => {
    useFakeTimers();
    const kv = spyKV({ 'nep:data:real': json(doc()), 'nep:draft': json(DRAFT) });
    await initPersistence(kv);
    // What startReanchorDraft does: the create draft moves to the stash.
    useDraftStore.setState({ draft: REANCHOR, stash: useDraftStore.getState().draft });
    useDraftStore.setState({ draft: { ...REANCHOR, anchor: { type: 'entry', id: 'e2' } } });
    await advance(300);
    await flush();
    expect(await kv.raw.get('nep:draft')).toBe(json(DRAFT));
    clearDraft(); // the re-anchor ends: the create draft is back in the active slot
    await advance(300);
    await flush();
    expect(useDraftStore.getState().draft).toEqual(DRAFT);
    expect(await kv.raw.get('nep:draft')).toBe(json(DRAFT));
    expect(writesTo(kv, 'nep:draft')).toBe(0);
  });

  it('a re-anchor session without a create draft stores nothing', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc()) });
    await initPersistence(kv);
    useDraftStore.setState({ draft: REANCHOR, stash: null });
    await flush();
    expect(await kv.raw.get('nep:draft')).toBeUndefined();
  });

  it('drops a re-anchor draft stored by an app closed mid-session', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc()), 'nep:draft': json(REANCHOR) });
    await initPersistence(kv);
    expect(useDraftStore.getState().draft).toBeNull();
    expect(await kv.raw.get('nep:draft')).toBeUndefined();
  });

  it('is removed after a wizard commit only once the document holding the new habit is stored', async () => {
    useFakeTimers();
    const kv = spyKV({ 'nep:data:real': json(doc()), 'nep:draft': json(DRAFT) });
    await initPersistence(kv);
    failWrites(kv, (k) => k === 'nep:data:real');
    // "Bắt đầu": the habit lands in the document and the draft is cleared at once.
    change(rename('đọc sách mỗi tối'));
    clearDraft();
    await advance(300);
    expect(state().saveState).toBe('error');
    expect(await kv.raw.get('nep:draft')).toBe(json(DRAFT));
    healWrites(kv);
    await advance(5_000); // the automatic retry stores the document, then the draft goes
    expect(state().saveState).toBe('idle');
    expect((await storedDoc(kv))?.identities.i1?.statement).toBe('đọc sách mỗi tối');
    expect(await kv.raw.get('nep:draft')).toBeUndefined();
  });
});

describe('cross-tab', () => {
  it('announces the new revision after each save', async () => {
    const otherTab = new BroadcastChannel('nep');
    const seen: unknown[] = [];
    otherTab.onmessage = (e: MessageEvent) => seen.push(e.data);
    try {
      await initPersistence(spyKV());
      change();
      await flush();
      await until(() => seen.some((m) => (m as { rev?: number }).rev === 1));
      expect(seen).toContainEqual({ type: 'rev', rev: 1, profile: 'real' });
    } finally {
      otherTab.close();
    }
  });

  it('adopts a newer stored revision announced by another tab, dropping its own older edit', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc({ rev: 5 })) });
    await initPersistence(kv);
    change(); // rev 6, not yet saved
    await kv.raw.set('nep:data:real', json(doc({ rev: 9 })));
    const otherTab = new BroadcastChannel('nep');
    try {
      otherTab.postMessage({ type: 'rev', rev: 9, profile: 'real' });
      await until(() => state().data.rev === 9);
      await new Promise((r) => setTimeout(r, 350));
      expect((await storedDoc(kv))?.rev).toBe(9);
    } finally {
      otherTab.close();
    }
  });

  it('ignores announcements for older revisions or another profile', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc({ rev: 5 })) });
    await initPersistence(kv);
    await kv.raw.set('nep:data:real', json(doc({ rev: 4 })));
    const otherTab = new BroadcastChannel('nep');
    try {
      otherTab.postMessage({ type: 'rev', rev: 4, profile: 'real' });
      otherTab.postMessage({ type: 'rev', rev: 50, profile: 'demo' });
      await new Promise((r) => setTimeout(r, 50));
      expect(state().data.rev).toBe(5);
      expect(kv.get).toHaveBeenCalledTimes(3); // profile, data, draft at hydrate only
    } finally {
      otherTab.close();
    }
  });

  it('re-reads storage when the app becomes visible again', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc({ rev: 5 })) });
    await initPersistence(kv);
    await kv.raw.set('nep:data:real', json(doc({ rev: 20 })));
    Object.defineProperty(document, 'visibilityState', { configurable: true, get: () => 'visible' });
    try {
      document.dispatchEvent(new Event('visibilitychange'));
      await until(() => state().data.rev === 20);
    } finally {
      delete (document as unknown as Record<string, unknown>).visibilityState;
    }
  });

  it('goes read-only when another tab saved a newer schema', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc({ rev: 5 })) });
    await initPersistence(kv);
    await kv.raw.set('nep:data:real', json({ ...doc({ rev: 6 }), schemaVersion: SCHEMA_VERSION + 1 }));
    const otherTab = new BroadcastChannel('nep');
    try {
      otherTab.postMessage({ type: 'rev', rev: 6, profile: 'real' });
      await until(() => state().status === 'readOnly');
    } finally {
      otherTab.close();
    }
  });
});

describe('snapshots', () => {
  it('never prunes the one just written, even when the clock is behind the older ones', async () => {
    const FUTURE = ['2027-01-01T00:00:00.000Z', '2027-01-02T00:00:00.000Z', '2027-01-03T00:00:00.000Z'];
    const initial: Record<string, string> = { 'nep:data:real': json(doc({ rev: 40 })) };
    for (const at of FUTURE) initial[`nep:backup:preimport:${at}`] = json(doc({ rev: 1 }));
    const kv = spyKV(initial);
    await initPersistence(kv);
    const before = json(state().data);
    await replaceAll(doc({ rev: 1 }));
    expect((await kv.raw.keys('nep:backup:preimport:')).sort()).toEqual([
      `nep:backup:preimport:${NOW_ISO}`,
      `nep:backup:preimport:${FUTURE[1]}`,
      `nep:backup:preimport:${FUTURE[2]}`,
    ]);
    expect(await kv.raw.get(`nep:backup:preimport:${NOW_ISO}`)).toBe(before);
  });

  it('keeps the corrupt raw through "Bắt đầu lại" when the clock is behind the older ones', async () => {
    const raw = '{"schemaVersion":1,"rev":12,';
    const initial: Record<string, string> = { 'nep:data:real': raw };
    for (const d of ['01', '02', '03']) initial[`nep:backup:corrupt:2027-01-${d}T00:00:00.000Z`] = '{"older":';
    const kv = spyKV(initial);
    await initPersistence(kv);
    await startFresh();
    expect(await kv.raw.get(`nep:backup:corrupt:${NOW_ISO}`)).toBe(raw);
  });

  describe("an older build's wipe copies", () => {
    const OTHERS: Record<string, string> = {
      'nep:backup:premigrate:2026-09-01T00:00:00.000Z': json(doc({ rev: 1 })),
      'nep:backup:preimport:2026-09-02T00:00:00.000Z': json(doc({ rev: 2 })),
      'nep:backup:corrupt:2026-09-03T00:00:00.000Z': '{"rev":3,',
    };
    const PREWIPE = {
      'nep:backup:prewipe:2026-09-04T00:00:00.000Z': json(doc({ rev: 4 })),
      'nep:backup:prewipe:2026-09-05T00:00:00.000Z': json(doc({ rev: 5 })),
    };
    const localKeys = () =>
      Array.from({ length: localStorage.length }, (_, i) => localStorage.key(i) ?? '')
        .filter((k) => k.startsWith('nep:'))
        .sort();

    afterEach(() => localStorage.clear());

    it('are deleted once the launch loaded, and every other snapshot stays', async () => {
      const kv = spyKV({ 'nep:data:real': json(doc({ rev: 7 })), ...OTHERS, ...PREWIPE }, 'indexeddb');
      await initPersistence(kv);
      expect(state().status).toBe('ready');
      expect((await kv.raw.keys('nep:backup:')).sort()).toEqual(Object.keys(OTHERS).sort());
      expect(await kv.raw.get('nep:data:real')).toBe(json(doc({ rev: 7 })));
    });

    it('are deleted from localStorage too, where every other key stays', async () => {
      const left: Record<string, string> = {
        'nep:data:real': json(doc({ rev: 3 })),
        'nep:draft': json(DRAFT),
        'nep:backup:preimport:2026-09-02T00:00:00.000Z': json(doc({ rev: 2 })),
        'nep:backup:prewipe:2026-09-04T00:00:00.000Z': json(doc({ rev: 4 })),
        'nep:theme': 'dark',
        'nep:kv': 'indexeddb',
      };
      for (const [k, v] of Object.entries(left)) localStorage.setItem(k, v);
      await initPersistence(spyKV({ 'nep:data:real': json(doc({ rev: 7 })) }, 'indexeddb'));
      expect(localKeys()).toEqual(Object.keys(left).filter((k) => !k.includes(':prewipe:')).sort());
    });

    it('are deleted from a localStorage store in use', async () => {
      const kv = spyKV({ 'nep:data:real': json(doc({ rev: 7 })), ...OTHERS, ...PREWIPE }, 'localstorage');
      await initPersistence(kv);
      expect((await kv.raw.keys('nep:backup:')).sort()).toEqual(Object.keys(OTHERS).sort());
    });

    it('stay while the launch shows the recovery screen or goes read-only, since nothing is written then', async () => {
      const broken = spyKV({ 'nep:data:real': '{broken', ...PREWIPE });
      await initPersistence(broken);
      expect(state().status).toBe('recovery');
      expect((await broken.raw.keys('nep:backup:prewipe:')).sort()).toEqual(Object.keys(PREWIPE).sort());
      const newer = spyKV({ 'nep:data:real': json({ ...doc(), schemaVersion: SCHEMA_VERSION + 1 }), ...PREWIPE });
      await initPersistence(newer);
      expect(state().status).toBe('readOnly');
      expect((await newer.raw.keys('nep:backup:prewipe:')).sort()).toEqual(Object.keys(PREWIPE).sort());
    });
  });

  it('keeps the newest 3 per reason', async () => {
    const kv = spyKV();
    await initPersistence(kv);
    for (let i = 0; i < 4; i++) await replaceAll(doc({ rev: i }));
    const keys = (await kv.raw.keys('nep:backup:preimport:')).sort();
    expect(keys).toHaveLength(3);
    const at = (ms: number) => new Date(NOW.getTime() + ms).toISOString();
    expect(keys).toEqual([1, 2, 3].map((ms) => `nep:backup:preimport:${at(ms)}`));
    expect(await listSnapshots()).toEqual([{ reason: 'preimport', at: at(3) }]);
  });
});

describe('replaceAll', () => {
  it('snapshots the current document, then replaces it with a higher rev and no draft', async () => {
    useFakeTimers();
    const kv = spyKV();
    await initPersistence(kv);
    change();
    change();
    useDraftStore.setState({ draft: DRAFT });
    await advance(300);
    const before = json(state().data);

    await replaceAll(doc({ rev: 1 }));

    expect(state().status).toBe('ready');
    expect(state().data.identities.i1?.statement).toBe('đọc sách');
    expect(state().data.rev).toBe(3);
    expect(state().undo).toBeNull();
    expect(useDraftStore.getState().draft).toBeNull();
    expect(await kv.raw.get('nep:draft')).toBeUndefined();
    expect((await storedDoc(kv))?.rev).toBe(3);
    expect(await kv.raw.get(`nep:backup:preimport:${NOW_ISO}`)).toBe(before);
  });

  it('restores from the recovery screen and keeps the corrupt raw as the preimport snapshot', async () => {
    const raw = '{broken';
    const kv = spyKV({ 'nep:data:real': raw });
    await initPersistence(kv);
    await replaceAll(doc({ rev: 1 }));
    expect(state().status).toBe('ready');
    expect(state().corruptRaw).toBeUndefined();
    expect((await storedDoc(kv))?.identities.i1?.statement).toBe('đọc sách');
    const preimport = await kv.raw.keys('nep:backup:preimport:');
    expect(await kv.raw.get(preimport[0] ?? '')).toBe(raw);
  });

  it('lands in the real profile when called from the demo', async () => {
    const kv = spyKV({ 'nep:profile': 'demo' });
    await initPersistence(kv);
    await replaceAll(doc({ rev: 1 }));
    expect(state().profile).toBe('real');
    expect(await kv.raw.get('nep:profile')).toBe('real');
    expect(await kv.raw.get('nep:data:demo')).toBeUndefined();
    expect((await storedDoc(kv))?.identities.i1?.statement).toBe('đọc sách');
  });

  it('counts a file rev of 2^53 as 2^50, so later edits still advance it', async () => {
    useFakeTimers();
    const kv = spyKV({ 'nep:data:real': json(doc({ rev: 5 })) });
    await initPersistence(kv);
    await replaceAll(doc({ rev: 2 ** 53 }));
    expect(state().data.rev).toBe(2 ** 50 + 1);
    expect((await storedDoc(kv))?.rev).toBe(2 ** 50 + 1);
    change();
    await flush();
    expect((await storedDoc(kv))?.rev).toBe(2 ** 50 + 2);
  });

  it('puts the import above a newer revision another tab stored', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc({ rev: 5 })) });
    await initPersistence(kv);
    await kv.raw.set('nep:data:real', json(doc({ rev: 9 }))); // the announcement never arrived
    await replaceAll(doc({ rev: 1 }));
    expect(state().data.rev).toBe(10);
    expect((await storedDoc(kv))?.rev).toBe(10);
  });

  it('counts a stored rev of 2^53 as 2^50', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc({ rev: 5 })) });
    await initPersistence(kv);
    await kv.raw.set('nep:data:real', json(doc({ rev: 2 ** 53 })));
    await replaceAll(doc({ rev: 1 }));
    expect(state().data.rev).toBe(2 ** 50 + 1);
  });
});

describe('destructive steps need their snapshot', () => {
  const failSnapshots = (kv: SpyKV) => failWrites(kv, (k) => k.startsWith('nep:backup:'));

  it('replaceAll refuses and changes nothing when the preimport copy cannot be written', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc({ rev: 7 })), 'nep:draft': json(DRAFT) });
    await initPersistence(kv);
    failSnapshots(kv);
    await expect(replaceAll(doc({ rev: 1, identities: {} }))).rejects.toThrow();
    expect((await storedDoc(kv))?.rev).toBe(7);
    expect(state().data.rev).toBe(7);
    expect(state().data.identities.i1).toBeDefined();
    expect(await kv.raw.get('nep:draft')).toBe(json(DRAFT));
  });

  it('wipeAll keeps no copy, so a store that refuses snapshots does not block it', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc({ rev: 7 })) });
    await initPersistence(kv);
    failSnapshots(kv);
    await wipeAll();
    expect(kv.set.mock.calls.filter(([k]) => k.startsWith('nep:backup:'))).toEqual([]);
    expect((await storedDoc(kv))?.progress.onboardingStep).toBe('welcome');
    expect(await kv.raw.keys('nep:backup:')).toEqual([]);
  });

  it('startFresh refuses, and the recovery screen stays, when the corrupt copy cannot be written', async () => {
    const raw = '{"schemaVersion":1,"rev":12,';
    const kv = spyKV({ 'nep:data:real': raw });
    failSnapshots(kv);
    await initPersistence(kv);
    expect(state().status).toBe('recovery');
    await expect(startFresh()).rejects.toThrow();
    expect(state().status).toBe('recovery');
    expect(await kv.raw.get('nep:data:real')).toBe(raw);
  });

  it('a full store refuses the import, and gives up no older snapshot to make room', async () => {
    const older: Record<string, string> = {
      'nep:backup:corrupt:2026-09-01T00:00:00.000Z': '{"rev":3,',
      'nep:backup:preimport:2026-09-02T00:00:00.000Z': json(doc({ rev: 2 })),
      'nep:backup:premigrate:2026-09-03T00:00:00.000Z': json(doc({ rev: 1 })),
    };
    const current = json(doc({ rev: 7 }));
    const kv = spyKV({ 'nep:data:real': current, ...older }, 'localstorage');
    await initPersistence(kv);
    failSnapshots(kv);
    await expect(replaceAll(doc({ rev: 1, identities: {} }))).rejects.toThrow();
    expect(await kv.raw.get('nep:data:real')).toBe(current);
    expect(state().data.identities.i1).toBeDefined();
    expect((await kv.raw.keys('nep:backup:')).sort()).toEqual(Object.keys(older).sort());
    expect(kv.del.mock.calls.filter(([k]) => k.startsWith('nep:backup:'))).toEqual([]);
  });

  it('replaceAll from recovery refuses while the stored value cannot be read', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc({ rev: 9 })) });
    kv.get.mockImplementation(async (k) => {
      if (k === 'nep:data:real') throw new Error('io');
      return kv.raw.get(k);
    });
    await initPersistence(kv);
    expect(state().status).toBe('recovery');
    await expect(replaceAll(doc({ rev: 1 }))).rejects.toThrow();
    expect((await storedDoc(kv))?.rev).toBe(9);
  });
});

describe('wipeAll', () => {
  /** One snapshot of each reason an earlier build could have written, the user's data in each. */
  const SNAPSHOTS: Record<string, string> = {
    'nep:backup:premigrate:2026-09-01T00:00:00.000Z': json(doc({ rev: 1 })),
    'nep:backup:preimport:2026-09-02T00:00:00.000Z': json(doc({ rev: 2 })),
    'nep:backup:corrupt:2026-09-03T00:00:00.000Z': '{"rev":3,',
    'nep:backup:prewipe:2026-09-04T00:00:00.000Z': json(doc({ rev: 4 })),
  };

  afterEach(() => localStorage.clear());

  it('resets to empty data, clears every draft and the demo, and leaves no snapshot behind', async () => {
    const kv = spyKV({
      'nep:data:real': json(doc({ rev: 7 })),
      'nep:data:demo': json(doc({ rev: 2 })),
      'nep:draft': json(DRAFT),
      'nep:draft:demo': json(DRAFT),
      ...SNAPSHOTS,
    });
    await initPersistence(kv);
    await wipeAll();
    expect(state().status).toBe('ready');
    expect(state().data.progress.onboardingStep).toBe('welcome');
    expect(state().data.identities).toEqual({});
    expect(state().data.rev).toBe(8);
    expect(useDraftStore.getState().draft).toBeNull();
    for (const k of ['nep:draft', 'nep:draft:demo', 'nep:data:demo']) expect(await kv.raw.get(k)).toBeUndefined();
    expect((await storedDoc(kv))?.rev).toBe(8);
    expect(await kv.raw.keys('nep:backup:')).toEqual([]);
    expect(kv.set.mock.calls.filter(([k]) => k.startsWith('nep:backup:'))).toEqual([]);
  });

  it('leaves no snapshot when the first write fails, and the retry stores the empty document later', async () => {
    useFakeTimers();
    const kv = spyKV({ 'nep:data:real': json(doc({ rev: 7 })), ...SNAPSHOTS });
    await initPersistence(kv);
    failWrites(kv, (k) => k === 'nep:data:real');
    await wipeAll();
    expect(state().saveState).toBe('error');
    expect(state().data.progress.onboardingStep).toBe('welcome');
    // Until the retry lands, the stored document is the old one: nothing is lost, and no copy is left.
    expect((await storedDoc(kv))?.identities.i1?.statement).toBe('đọc sách');
    expect(await kv.raw.keys('nep:backup:')).toEqual([]);
    healWrites(kv);
    await advance(5_000);
    expect(state().saveState).toBe('idle');
    expect((await storedDoc(kv))?.progress.onboardingStep).toBe('welcome');
    expect((await storedDoc(kv))?.rev).toBe(8);
    expect(await kv.raw.keys('nep:backup:')).toEqual([]);
  });

  it('removes what a localStorage fallback left, and keeps the theme and the IndexedDB marker', async () => {
    const left: Record<string, string> = {
      'nep:data:real': json(doc({ rev: 3 })),
      'nep:data:demo': json(doc({ rev: 1 })),
      'nep:draft': json(DRAFT),
      'nep:draft:demo': json(DRAFT),
      'nep:backup:preimport:2026-09-02T00:00:00.000Z': json(doc({ rev: 2 })),
      'nep:profile': 'demo',
      'nep:theme': 'dark',
      'nep:kv': 'indexeddb',
    };
    for (const [k, v] of Object.entries(left)) localStorage.setItem(k, v);
    await initPersistence(spyKV({ 'nep:data:real': json(doc({ rev: 7 })) }, 'indexeddb'));
    await wipeAll();
    const kept = Array.from({ length: localStorage.length }, (_, i) => localStorage.key(i) ?? '');
    expect(kept.filter((k) => k.startsWith('nep:')).sort()).toEqual(['nep:kv', 'nep:theme']);
  });

  it('lands above a newer revision another tab stored', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc({ rev: 5 })) });
    await initPersistence(kv);
    await kv.raw.set('nep:data:real', json(doc({ rev: 9 }))); // the announcement never arrived
    await wipeAll();
    expect(state().data.rev).toBe(10);
    expect((await storedDoc(kv))?.rev).toBe(10);
  });
});

describe('profiles', () => {
  it('switches to a demo built for today and back, keeping real data and the real draft', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc()), 'nep:draft': json(DRAFT) });
    await initPersistence(kv);

    await switchProfile('demo');
    expect(state().profile).toBe('demo');
    expect(await kv.raw.get('nep:profile')).toBe('demo');
    expect(useDraftStore.getState().draft).toBeNull();
    expect(await storedDoc(kv, 'demo')).toBeDefined();
    expect(await kv.raw.get('nep:draft')).toBe(json(DRAFT));

    await switchProfile('real');
    expect(state().profile).toBe('real');
    expect(state().data.identities.i1?.statement).toBe('đọc sách');
    expect(useDraftStore.getState().draft).toEqual(DRAFT);
    expect(await kv.raw.get('nep:data:demo')).toBeUndefined();
  });

  it('keeps a real edit whose save was failing, stores it from the demo, and has it back on return', async () => {
    useFakeTimers();
    const kv = spyKV({ 'nep:data:real': json(doc()) });
    await initPersistence(kv);
    failWrites(kv, (k) => k === 'nep:data:real');
    change(rename('chạy bộ'));
    await advance(300);
    expect(state().saveState).toBe('error');

    await switchProfile('demo');
    expect(state().profile).toBe('demo');
    healWrites(kv); // storage recovers while the demo is open
    await advance(60_000);
    expect((await storedDoc(kv))?.identities.i1?.statement).toBe('chạy bộ');

    await switchProfile('real');
    expect(state().data.identities.i1?.statement).toBe('chạy bộ');
    expect(state().saveState).toBe('idle');
  });

  it('brings the unsaved real edit back while saving still fails, with the error showing again', async () => {
    useFakeTimers();
    const kv = spyKV({ 'nep:data:real': json(doc()) });
    await initPersistence(kv);
    failWrites(kv, (k) => k === 'nep:data:real');
    change(rename('chạy bộ'));
    await advance(300);
    await switchProfile('demo');
    await advance(60_000);
    await switchProfile('real');
    expect(state().profile).toBe('real');
    expect(state().data.identities.i1?.statement).toBe('chạy bộ');
    expect(state().saveState).toBe('error');
    expect((await storedDoc(kv))?.identities.i1?.statement).toBe('đọc sách');
  });

  it('lets a newer save from another tab win over the parked edit', async () => {
    useFakeTimers();
    const kv = spyKV({ 'nep:data:real': json(doc()) });
    await initPersistence(kv);
    failWrites(kv, (k) => k === 'nep:data:real');
    change(rename('chạy bộ')); // rev 6, unsaved
    await advance(300);
    await switchProfile('demo');
    await kv.raw.set('nep:data:real', json(doc({ rev: 10 }))); // another tab saved rev 10
    healWrites(kv);
    await advance(60_000);
    await switchProfile('real');
    expect(state().data.rev).toBe(10);
    expect((await storedDoc(kv))?.rev).toBe(10);
  });

  it('stays in the current profile when the demo cannot be built', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc()) });
    await initPersistence(kv);
    seedControl.fail = true;
    await expect(switchProfile('demo')).rejects.toThrow('seed failed');
    expect(state().profile).toBe('real');
    expect(state().data.rev).toBe(5);
    expect(await kv.raw.get('nep:profile')).toBeUndefined();
  });
});

describe('export and raw download', () => {
  it('exports a backup named by date and marks the export', async () => {
    await initPersistence(spyKV());
    expect(await exportBackup()).toBe('downloaded');
    const [filename, body] = vi.mocked(device.exportJsonFile).mock.calls[0] ?? [];
    expect(filename).toBe('nep-sao-luu-2026-10-22.json');
    expect(JSON.parse(body ?? '{}')).toMatchObject({ kind: 'nep-backup', format: 1 });
    expect(state().data.progress.lastExportAt).toBeDefined();
  });

  it('does not mark a cancelled export', async () => {
    await initPersistence(spyKV());
    vi.mocked(device.exportJsonFile).mockResolvedValueOnce('cancelled');
    expect(await exportBackup()).toBe('cancelled');
    expect(state().data.progress.lastExportAt).toBeUndefined();
  });

  it('downloads the raw corrupt value from recovery', async () => {
    const raw = '{"schemaVersion":1,';
    await initPersistence(spyKV({ 'nep:data:real': raw }));
    expect(await downloadRaw()).toBe(true);
    expect(device.exportJsonFile).toHaveBeenCalledWith('nep-du-lieu-goc-2026-10-22.json', raw);
  });

  it('downloads the current document as a backup that "Khôi phục từ tệp" accepts', async () => {
    await initPersistence(spyKV({ 'nep:data:real': json(doc()) }));
    expect(await downloadRaw()).toBe(true);
    const [filename, body] = vi.mocked(device.exportJsonFile).mock.calls[0] ?? [];
    expect(filename).toBe('nep-du-lieu-goc-2026-10-22.json');
    const parsed = parseBackup(body ?? '');
    expect(parsed.ok && parsed.data.identities.i1?.statement).toBe('đọc sách');
  });
});

describe('backups from the demo', () => {
  const statements = (body: string) => {
    const parsed = parseBackup(body);
    return parsed.ok ? Object.values(parsed.data.identities).map((i) => i.statement) : null;
  };

  it('are of the real document, and mark nothing', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc()) });
    await initPersistence(kv);
    await switchProfile('demo');
    const demo = state().data;
    expect(await exportBackup()).toBe('downloaded');
    expect(statements(lastExportBody())).toEqual(['đọc sách']);
    expect(state().data).toBe(demo);
    expect(await downloadRaw()).toBe(true);
    expect(statements(lastExportBody())).toEqual(['đọc sách']);
    await switchProfile('real');
    expect(state().data.progress.lastExportAt).toBeUndefined();
  });

  it('include a real edit whose save was failing', async () => {
    useFakeTimers();
    const kv = spyKV({ 'nep:data:real': json(doc()) });
    await initPersistence(kv);
    failWrites(kv, (k) => k === 'nep:data:real');
    change(rename('chạy bộ'));
    await advance(300);
    await switchProfile('demo');
    await exportBackup();
    expect(statements(lastExportBody())).toEqual(['chạy bộ']);
  });

  it('work on a launch that opens straight into the demo', async () => {
    await initPersistence(spyKV({ 'nep:profile': 'demo', 'nep:data:real': json(doc()) }));
    expect(state().profile).toBe('demo');
    await exportBackup();
    expect(statements(lastExportBody())).toEqual(['đọc sách']);
  });

  it('refuse when there is no real document to back up', async () => {
    await initPersistence(spyKV({ 'nep:profile': 'demo', 'nep:data:real': '{broken' }));
    expect(state().profile).toBe('demo');
    await expect(exportBackup()).rejects.toThrow();
    expect(device.exportJsonFile).not.toHaveBeenCalled();
  });
});

describe('startFresh', () => {
  it('keeps the corrupt snapshot and starts over from empty data', async () => {
    const raw = '{"schemaVersion":1,"rev":12,';
    const kv = spyKV({ 'nep:data:real': raw, 'nep:draft': json(DRAFT) });
    await initPersistence(kv);
    await startFresh();
    expect(state().status).toBe('ready');
    expect(state().data.progress.onboardingStep).toBe('welcome');
    expect(await kv.raw.get(`nep:backup:corrupt:${NOW_ISO}`)).toBe(raw);
    expect((await storedDoc(kv))?.progress.onboardingStep).toBe('welcome');
    expect(await kv.raw.get('nep:draft')).toBeUndefined();
  });

  it('does nothing outside recovery', async () => {
    const kv = spyKV({ 'nep:data:real': json(doc()) });
    await initPersistence(kv);
    await startFresh();
    expect(state().data.rev).toBe(5);
  });

  it('starts over from a broken value carrying rev 2^53 with a document that loads again', async () => {
    const kv = spyKV({ 'nep:data:real': json({ schemaVersion: SCHEMA_VERSION, rev: 2 ** 53 }) });
    await initPersistence(kv);
    expect(state().status).toBe('recovery');
    await startFresh();
    expect((await storedDoc(kv))?.rev).toBe(2 ** 50 + 1);
    await initPersistence(kv);
    expect(state().status).toBe('ready');
    expect(state().data.progress.onboardingStep).toBe('welcome');
  });
});

describe('a tab left on the recovery screen', () => {
  const BROKEN = '{"schemaVersion":1,"rev":12,';

  it('leaves it when another tab stores a healthy document and says so', async () => {
    const kv = spyKV({ 'nep:data:real': BROKEN });
    await initPersistence(kv);
    expect(state().status).toBe('recovery');
    await kv.raw.set('nep:data:real', json(doc({ rev: 15 })));
    const otherTab = new BroadcastChannel('nep');
    try {
      otherTab.postMessage({ type: 'rev', rev: 15, profile: 'real' });
      await until(() => state().status === 'ready');
      expect(state().data.rev).toBe(15);
      expect((await storedDoc(kv))?.rev).toBe(15);
    } finally {
      otherTab.close();
    }
  });

  it('"Bắt đầu lại" adopts a healthy document another tab stored, instead of overwriting it', async () => {
    const kv = spyKV({ 'nep:data:real': BROKEN });
    await initPersistence(kv);
    await kv.raw.set('nep:data:real', json(doc({ rev: 15 }))); // the announcement never arrived
    await startFresh();
    expect(state().status).toBe('ready');
    expect(state().data.rev).toBe(15);
    expect((await storedDoc(kv))?.rev).toBe(15);
  });

  it('"Bắt đầu lại" keeps a copy of a different broken value before replacing it', async () => {
    const other = '{"schemaVersion":1,"rev":13,';
    const kv = spyKV({ 'nep:data:real': BROKEN });
    await initPersistence(kv);
    await kv.raw.set('nep:data:real', other);
    setFixedNow(new Date(NOW.getTime() + 1000));
    await startFresh();
    const copies = await Promise.all((await kv.raw.keys('nep:backup:corrupt:')).map((k) => kv.raw.get(k)));
    expect(copies.sort()).toEqual([BROKEN, other].sort());
    expect((await storedDoc(kv))?.progress.onboardingStep).toBe('welcome');
  });

  it('"Bắt đầu lại" does not overwrite what another tab wrote between the check and the write', async () => {
    const other = '{"schemaVersion":1,"rev":13,';
    const kv = spyKV({ 'nep:data:real': BROKEN });
    await initPersistence(kv);
    await kv.raw.set('nep:data:real', other);
    // The other tab saves a healthy document while this tab writes its snapshot.
    kv.set.mockImplementation(async (k, v) => {
      await kv.raw.set(k, v);
      if (k.startsWith('nep:backup:corrupt:')) await kv.raw.set('nep:data:real', json(doc({ rev: 20 })));
    });
    await startFresh();
    expect(state().status).toBe('ready');
    expect(state().data.rev).toBe(20);
    expect((await storedDoc(kv))?.rev).toBe(20);
  });

  it('a restore snapshots what storage holds now, not the value seen at launch', async () => {
    const other = '{"schemaVersion":1,"rev":13,';
    const kv = spyKV({ 'nep:data:real': BROKEN });
    await initPersistence(kv);
    await kv.raw.set('nep:data:real', other);
    await replaceAll(doc({ rev: 1 }));
    const preimport = await kv.raw.keys('nep:backup:preimport:');
    expect(await kv.raw.get(preimport[0] ?? '')).toBe(other);
  });
});

describe('durable storage request', () => {
  it('asks once onboarding completes in the real profile', async () => {
    await initPersistence(spyKV());
    change((d) => ({ ...d, progress: { ...d.progress, onboardingStep: 'summary' } }));
    expect(device.requestPersist).not.toHaveBeenCalled();
    change((d) => ({ ...d, progress: { ...d.progress, onboardingStep: 'done' } }));
    expect(device.requestPersist).toHaveBeenCalledTimes(1);
  });

  it('does not ask for the demo', async () => {
    await initPersistence(spyKV({ 'nep:profile': 'demo' }));
    expect(device.requestPersist).not.toHaveBeenCalled();
  });

  it('asks again at every launch of the installed app once onboarding is done, never in a browser tab', async () => {
    const onboarded = doc();
    const midway = doc();
    midway.progress = { ...midway.progress, onboardingStep: 'summary' };
    await initPersistence(spyKV({ 'nep:data:real': json(onboarded) }));
    expect(device.requestPersist).not.toHaveBeenCalled();
    stopPersistence();

    Object.defineProperty(navigator, 'standalone', { configurable: true, value: true });
    try {
      await initPersistence(spyKV({ 'nep:data:real': json(midway) }));
      expect(device.requestPersist).not.toHaveBeenCalled();
      stopPersistence();
      await initPersistence(spyKV({ 'nep:data:real': json(onboarded) }));
      expect(device.requestPersist).toHaveBeenCalledTimes(1);
    } finally {
      delete (navigator as unknown as Record<string, unknown>).standalone;
    }
  });
});

describe('update check on resume', () => {
  const resume = () => {
    Object.defineProperty(document, 'visibilityState', { configurable: true, get: () => 'visible' });
    try {
      document.dispatchEvent(new Event('visibilitychange'));
    } finally {
      delete (document as unknown as Record<string, unknown>).visibilityState;
    }
  };

  it('asks for a new version when the app comes back, at most once an hour', async () => {
    await initPersistence(spyKV({ 'nep:data:real': json(doc({ rev: 5 })) }));
    // Launch already checked.
    resume();
    expect(device.checkForAppUpdate).not.toHaveBeenCalled();
    setFixedNow(new Date(NOW.getTime() + 61 * 60_000));
    resume();
    expect(device.checkForAppUpdate).toHaveBeenCalledTimes(1);
    setFixedNow(new Date(NOW.getTime() + 90 * 60_000));
    resume();
    expect(device.checkForAppUpdate).toHaveBeenCalledTimes(1);
  });
});

describe('service worker update', () => {
  const offerUpdate = () => {
    const call = vi.mocked(device.registerServiceWorker).mock.calls[0];
    if (!call) throw new Error('service worker not registered');
    const reload = vi.fn();
    call[0](reload);
    return reload;
  };

  it('is registered at init and offers a reload toast', async () => {
    await initPersistence(spyKV());
    const reload = offerUpdate();
    expect(useUIStore.getState().updateReady).toBe(reload);
    const toast = useUIStore.getState().toast;
    expect(toast?.text).toBe('Đã có bản cập nhật.');
    toast?.actions?.[0]?.onClick();
    expect(reload).toHaveBeenCalled();
  });

  it('waits until the wizard or onboarding is left', async () => {
    await initPersistence(spyKV());
    window.location.hash = '#/new/behavior';
    offerUpdate();
    expect(useUIStore.getState().toast).toBeNull();
    window.location.hash = '#/onboarding/list';
    window.dispatchEvent(new HashChangeEvent('hashchange'));
    expect(useUIStore.getState().toast).toBeNull();
    window.location.hash = '#/';
    window.dispatchEvent(new HashChangeEvent('hashchange'));
    await until(() => useUIStore.getState().toast !== null);
    expect(useUIStore.getState().toast?.text).toBe('Đã có bản cập nhật.');
  });

  it('never replaces a toast that is showing', async () => {
    await initPersistence(spyKV());
    showToast({ text: 'Đã ghi: Mở sách, đọc 1 trang' });
    offerUpdate();
    expect(useUIStore.getState().toast?.text).toBe('Đã ghi: Mở sách, đọc 1 trang');
    dismissToast();
    expect(useUIStore.getState().toast?.text).toBe('Đã có bản cập nhật.');
  });
});
