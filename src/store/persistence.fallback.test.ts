import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

// openKV + hydrate together, on fake-indexeddb: a returning user whose IndexedDB misbehaves at launch.

vi.mock('../platform/device', async (importOriginal) => {
  const real = await importOriginal<typeof import('../platform/device')>();
  return { ...real, requestPersist: vi.fn(async () => true), registerServiceWorker: vi.fn(), checkForAppUpdate: vi.fn() };
});

const idbControl = vi.hoisted(() => ({ set: 'ok' as 'ok' | 'reject' | 'hang' }));
vi.mock('idb-keyval', async (importOriginal) => {
  const real = await importOriginal<typeof import('idb-keyval')>();
  return {
    ...real,
    set: (...args: Parameters<typeof real.set>) =>
      idbControl.set === 'hang'
        ? new Promise<void>(() => {})
        : idbControl.set === 'reject'
          ? Promise.reject(new DOMException('disk full', 'QuotaExceededError'))
          : real.set(...args),
  };
});

import { emptyData } from '../domain/empty';
import type { AppData, HabitDraft } from '../domain/types';
import { setFixedNow } from '../platform/clock';
import { openKV, type KVStore } from '../platform/kv';
import { useAppStore } from './appStore';
import { useDraftStore } from './draftStore';
import { flush, initPersistence, stopPersistence } from './persistence';

const NOW = new Date('2026-10-22T07:30:00+07:00');
const CREATED = '2026-10-01T01:00:00.000Z';
const state = () => useAppStore.getState();

function userDoc(): AppData {
  const base = emptyData(CREATED);
  return {
    ...base,
    rev: 40,
    progress: { ...base.progress, onboardingStep: 'done', ratedAt: CREATED },
    identities: { i1: { id: 'i1', statement: 'đọc sách', order: 1000, createdAt: CREATED, updatedAt: CREATED } },
  };
}

function reset(): void {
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
}

/** The edit apply() would make: rev + 1 on the loaded document. */
function edit(): void {
  const d = state().data;
  useAppStore.setState({ data: { ...d, rev: d.rev + 1, progress: { ...d.progress, lastExportAt: CREATED } } });
}

let idb: KVStore;

beforeEach(async () => {
  setFixedNow(NOW);
  localStorage.clear();
  idbControl.set = 'ok';
  reset();
  // An earlier launch: the user's document lives in IndexedDB.
  idb = await openKV();
  await idb.set('nep:data:real', JSON.stringify(userDoc()));
});

afterEach(async () => {
  stopPersistence();
  setFixedNow(null);
  vi.useRealTimers();
  idbControl.set = 'ok';
  for (const k of await idb.keys('')) await idb.del(k);
});

describe('a returning user whose IndexedDB cannot be written at launch', () => {
  it('lands on their data when writes are refused, and an edit shows the save error instead of going elsewhere', async () => {
    idbControl.set = 'reject';
    const kv = await openKV();
    await initPersistence(kv);
    expect({ status: state().status, kind: state().storageKind, step: state().data.progress.onboardingStep }).toEqual({
      status: 'ready',
      kind: 'indexeddb',
      step: 'done',
    });
    edit();
    await flush();
    expect(state().saveState).toBe('error');
    expect(localStorage.getItem('nep:data:real')).toBeNull();
  });

  it('lands on their data when writes hang, and a hung save turns into the save error', async () => {
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
    idbControl.set = 'hang';
    const opening = openKV();
    await vi.advanceTimersByTimeAsync(1500);
    const kv = await opening;
    await initPersistence(kv);
    expect(state().status).toBe('ready');
    expect(state().storageKind).toBe('indexeddb');
    expect(state().data.progress.onboardingStep).toBe('done');
    edit();
    await vi.advanceTimersByTimeAsync(300);
    expect(state().saveState).toBe('saving');
    await vi.advanceTimersByTimeAsync(10_000);
    expect(state().saveState).toBe('error');
    expect(localStorage.getItem('nep:data:real')).toBeNull();
  });

  it('gets the recovery screen, not onboarding, when IndexedDB does not open at all', async () => {
    vi.stubGlobal('indexedDB', undefined);
    try {
      const kv = await openKV();
      expect(kv.kind).toBe('localstorage');
      await initPersistence(kv);
      expect(state().status).toBe('recovery');
      expect(localStorage.getItem('nep:data:real')).toBeNull();
    } finally {
      vi.unstubAllGlobals();
    }
  });
});

describe('a document a localStorage launch left behind, once IndexedDB opens', () => {
  const DRAFT: HabitDraft = { mode: 'create', laws: {}, dismissed: [], startedAt: NOW.toISOString(), behavior: 'Đọc sách' };
  const nepKeys = () =>
    Array.from({ length: localStorage.length }, (_, i) => localStorage.key(i) ?? '')
      .filter((k) => k.startsWith('nep:'))
      .sort();

  beforeEach(async () => {
    // The first launch: IndexedDB hung, so the user onboarded and logged in localStorage.
    await idb.del('nep:data:real');
    localStorage.setItem('nep:data:real', JSON.stringify(userDoc()));
    localStorage.setItem('nep:draft', JSON.stringify(DRAFT));
    localStorage.setItem('nep:backup:corrupt:2026-10-01T00:00:00.000Z', '{"rev":3,');
    localStorage.setItem('nep:profile', 'real');
    localStorage.setItem('nep:theme', 'dark');
  });

  it('moves it and its draft into IndexedDB, announces its rev, and clears the localStorage copies', async () => {
    const otherTab = new BroadcastChannel('nep');
    const seen: unknown[] = [];
    otherTab.onmessage = (e: MessageEvent) => seen.push(e.data);
    try {
      const kv = await openKV();
      expect(kv.kind).toBe('indexeddb');
      await initPersistence(kv);
      expect(state().status).toBe('ready');
      expect(state().data.identities.i1?.statement).toBe('đọc sách');
      expect(useDraftStore.getState().draft).toEqual(DRAFT);
      expect((JSON.parse((await idb.get('nep:data:real')) ?? '{}') as AppData).rev).toBe(40);
      expect(await idb.get('nep:draft')).toBe(JSON.stringify(DRAFT));
      expect(nepKeys()).toEqual(['nep:kv', 'nep:theme']);
      await vi.waitFor(() => expect(seen).toContainEqual({ type: 'rev', rev: 40, profile: 'real' }));
    } finally {
      otherTab.close();
    }
  });

  it('leaves a value that does not decode alone, and starts fresh in IndexedDB', async () => {
    localStorage.setItem('nep:data:real', '{broken');
    await initPersistence(await openKV());
    expect(state().status).toBe('ready');
    expect(state().data.progress.onboardingStep).toBe('welcome');
    expect(localStorage.getItem('nep:data:real')).toBe('{broken');
  });

  it('keeps the localStorage copies while IndexedDB refuses the move', async () => {
    const kv = await openKV();
    idbControl.set = 'reject';
    await initPersistence(kv);
    expect(state().data.identities.i1?.statement).toBe('đọc sách');
    expect(state().saveState).toBe('error');
    expect(localStorage.getItem('nep:data:real')).toBe(JSON.stringify(userDoc()));
    expect(localStorage.getItem('nep:draft')).toBe(JSON.stringify(DRAFT));
  });
});
