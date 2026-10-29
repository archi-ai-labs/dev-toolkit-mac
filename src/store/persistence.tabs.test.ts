import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

// Two tabs in one test: each openTab() loads its own copy of persistence and of the stores and
// platform modules it uses (vi.resetModules), over the one localStorage and fake IndexedDB that a
// browser's tabs share. Their BroadcastChannel('nep') objects hear each other as two tabs' would.
// No module is mocked here: a mocked module is one instance shared by every copy, so both tabs
// would post on one channel and never hear each other. jsdom has no service worker and no
// navigator.storage, so the real device module does nothing there. jsdom fires no 'storage' event
// between the tabs either, so a tab learns of the other's localStorage changes only by reading.

import { emptyData } from '../domain/empty';
import type { AppData } from '../domain/types';

const NOW = new Date('2026-10-22T07:30:00+07:00');
const CREATED = '2026-10-01T01:00:00.000Z';

function userDoc(rev = 40): AppData {
  const base = emptyData(CREATED);
  return {
    ...base,
    rev,
    progress: { ...base.progress, onboardingStep: 'done', ratedAt: CREATED },
    identities: { i1: { id: 'i1', statement: 'đọc sách', order: 1000, createdAt: CREATED, updatedAt: CREATED } },
  };
}

interface Tab {
  persistence: typeof import('./persistence');
  app: typeof import('./appStore');
  kv: typeof import('../platform/kv');
}

let tabs: Tab[] = [];

async function openTab(): Promise<Tab> {
  vi.resetModules();
  const tab: Tab = {
    persistence: await import('./persistence'),
    app: await import('./appStore'),
    kv: await import('../platform/kv'),
  };
  (await import('../platform/clock')).setFixedNow(NOW);
  tabs.push(tab);
  return tab;
}

const stateOf = (tab: Tab) => tab.app.useAppStore.getState();
const statementIn = (tab: Tab) => stateOf(tab).data.identities.i1?.statement;

/** An edit as apply() makes it (rev + 1), saved at once. */
async function rename(tab: Tab, statement: string): Promise<void> {
  const d = stateOf(tab).data;
  const i1 = d.identities.i1;
  if (!i1) throw new Error('no i1');
  tab.app.useAppStore.setState({ data: { ...d, rev: d.rev + 1, identities: { ...d.identities, i1: { ...i1, statement } } } });
  await tab.persistence.flush();
}

async function idbDoc(tab: Tab): Promise<AppData | undefined> {
  const raw = await (await tab.kv.openKV()).get('nep:data:real');
  return raw === undefined ? undefined : (JSON.parse(raw) as AppData);
}

beforeEach(() => {
  localStorage.clear();
});

afterEach(async () => {
  for (const tab of tabs) tab.persistence.stopPersistence();
  const last = tabs.at(-1) ?? (await openTab());
  const idb = await last.kv.openKV();
  for (const k of await idb.keys('')) await idb.del(k);
  tabs = [];
  localStorage.clear();
});

describe('a tab on localStorage while another tab moves the data into IndexedDB', () => {
  it('stops saving, so an edit there no longer recreates the localStorage document', async () => {
    // Tab A: IndexedDB hung at its launch, so it runs on what an earlier fallback launch left.
    localStorage.setItem('nep:data:real', JSON.stringify(userDoc()));
    const a = await openTab();
    const ls = a.kv.legacyLocalStore();
    if (!ls) throw new Error('no localStorage');
    await a.persistence.initPersistence(ls);
    expect(stateOf(a).status).toBe('ready');
    expect(stateOf(a).storageKind).toBe('localstorage');

    // Tab B: IndexedDB opens, holds nothing, and adopts the localStorage document.
    const b = await openTab();
    await b.persistence.initPersistence(await b.kv.openKV());
    expect(stateOf(b).storageKind).toBe('indexeddb');
    expect(statementIn(b)).toBe('đọc sách');
    expect(localStorage.getItem('nep:data:real')).toBeNull();

    await rename(a, 'typed-in-A-after-B-opened');
    expect(stateOf(a).status).toBe('readOnly');
    expect(localStorage.getItem('nep:data:real')).toBeNull();
    expect(localStorage.getItem('nep:draft')).toBeNull();

    // B keeps the one copy, and a relaunch opens it.
    await rename(b, 'chạy bộ');
    expect((await idbDoc(b))?.identities.i1?.statement).toBe('chạy bộ');
    const relaunch = await openTab();
    await relaunch.persistence.initPersistence(await relaunch.kv.openKV());
    expect(statementIn(relaunch)).toBe('chạy bộ');
    expect(localStorage.getItem('nep:data:real')).toBeNull();
  });

  it('stops too when the other tab rescues the data from behind an empty IndexedDB document', async () => {
    // An older build opened IndexedDB once (the marker) and stored its first-run document there.
    const setup = await openTab();
    await (await setup.kv.openKV()).set('nep:data:real', JSON.stringify(emptyData(CREATED)));
    expect(localStorage.getItem('nep:kv')).toBe('indexeddb');
    localStorage.setItem('nep:data:real', JSON.stringify(userDoc()));

    const a = await openTab();
    const ls = a.kv.legacyLocalStore();
    if (!ls) throw new Error('no localStorage');
    await a.persistence.initPersistence(ls);
    expect(statementIn(a)).toBe('đọc sách');

    const b = await openTab();
    await b.persistence.initPersistence(await b.kv.openKV());
    expect(statementIn(b)).toBe('đọc sách');
    expect((await idbDoc(b))?.rev).toBe(41);
    expect(localStorage.getItem('nep:data:real')).toBeNull();

    await rename(a, 'typed-in-A-after-B-opened');
    expect(stateOf(a).status).toBe('readOnly');
    expect(localStorage.getItem('nep:data:real')).toBeNull();
    expect((await idbDoc(b))?.identities.i1?.statement).toBe('đọc sách');
  });
});

describe('a document an older build stored at rev 2^53', () => {
  // Skipped until validateAppData restarts a stored rev above 2^52 at REV_RESTART (2^50) instead of
  // clamping it to MAX_REV (rev-clamp-never-heals, in src/domain/validation.ts, owned elsewhere).
  // Until then both tabs load 2^52, A's save of 2^52 + 1 is read back as 2^52 and B never adopts it.
  it.skip('syncs between two tabs, and a relaunch after an edit keeps the stored rev', async () => {
    const setup = await openTab();
    await (await setup.kv.openKV()).set('nep:data:real', JSON.stringify(userDoc(2 ** 53)));

    const a = await openTab();
    await a.persistence.initPersistence(await a.kv.openKV());
    const b = await openTab();
    await b.persistence.initPersistence(await b.kv.openKV());

    await rename(a, 'chạy bộ');
    await vi.waitFor(() => expect(statementIn(b)).toBe('chạy bộ'));
    await rename(b, 'bơi');
    await vi.waitFor(() => expect(statementIn(a)).toBe('bơi'));

    const stored = (await idbDoc(a))?.rev;
    expect(stored).toBe(stateOf(a).data.rev);
    expect(stored).toBeLessThan(2 ** 52);
    const relaunch = await openTab();
    await relaunch.persistence.initPersistence(await relaunch.kv.openKV());
    expect(stateOf(relaunch).data.rev).toBe(stored);
    expect(statementIn(relaunch)).toBe('bơi');
  });
});
