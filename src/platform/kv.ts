import { createStore, del as idbDel, get as idbGet, keys as idbKeys, set as idbSet, type UseStore } from 'idb-keyval';
import { STORAGE_PREFIX } from '../config';

// String key-value storage behind one interface, so IndexedDB, localStorage, memory and a
// future native-file adapter are byte-identical. Architecture §5.

export interface KVStore {
  readonly kind: 'indexeddb' | 'localstorage' | 'memory' | 'native-file';
  get(key: string): Promise<string | undefined>;
  set(key: string, value: string): Promise<void>;
  del(key: string): Promise<void>;
  keys(prefix: string): Promise<string[]>;
}

const IDB_NAME = 'nep';
const IDB_STORE = 'kv';
const PROBE_KEY = `${STORAGE_PREFIX}probe`;
const PROBE_TIMEOUT_MS = 1500;
/** A cold start on a slow phone can take longer than the first probe allows. */
const PROBE_RETRY_TIMEOUT_MS = 5000;
/** Once open, an IndexedDB call that never settles is turned into an error, so a hung write shows
 *  the save-error banner and retries instead of blocking the save queue forever. */
const IDB_OP_TIMEOUT_MS = 10_000;
const THEME_KEY = `${STORAGE_PREFIX}theme`;
/** localStorage marker: IndexedDB has held this origin's data. Lets persistence tell a returning
 *  user whose IndexedDB failed to open from a first run. */
const MARKER_KEY = `${STORAGE_PREFIX}kv`;
/** The real document (store/persistence.ts KEYS.data('real')); its presence decides whether an
 *  IndexedDB that cannot be written is still the store to use, and its removal from localStorage
 *  tells a session there that the data moved (onLocalDataChange). */
const REAL_DATA_KEY = `${STORAGE_PREFIX}data:real`;

class KVTimeout extends Error {}

/** Rejects with KVTimeout after `ms`; Safari has shipped IndexedDB opens that never settle. */
function withTimeout<T>(p: Promise<T>, ms: number): Promise<T> {
  return new Promise<T>((resolve, reject) => {
    const timer = setTimeout(() => reject(new KVTimeout('kv timed out')), ms);
    p.then(
      (v) => {
        clearTimeout(timer);
        resolve(v);
      },
      (e: unknown) => {
        clearTimeout(timer);
        reject(e instanceof Error ? e : new Error(String(e)));
      },
    );
  });
}

type ProbeResult = 'ok' | 'timeout' | 'failed';

/** A store is usable only if a value written can be read back and removed. */
async function probe(store: KVStore, ms: number): Promise<ProbeResult> {
  const token = `${Date.now()}-${Math.random()}`;
  try {
    await withTimeout(
      (async () => {
        await store.set(PROBE_KEY, token);
        const back = await store.get(PROBE_KEY);
        await store.del(PROBE_KEY);
        if (back !== token) throw new Error('kv probe read mismatch');
      })(),
      ms,
    );
    return 'ok';
  } catch (e) {
    return e instanceof KVTimeout ? 'timeout' : 'failed';
  }
}

/** True when the store answers a read of the real document with a value. */
async function servesDocument(store: KVStore, ms: number): Promise<boolean> {
  try {
    return (await withTimeout(store.get(REAL_DATA_KEY), ms)) !== undefined;
  } catch {
    return false;
  }
}

function indexedDbKV(): KVStore | null {
  if (typeof indexedDB === 'undefined' || indexedDB === null) return null;
  let store: UseStore;
  try {
    store = createStore(IDB_NAME, IDB_STORE);
  } catch {
    return null;
  }
  // idb-keyval can throw synchronously (a blocked open); `async` turns that into a rejection.
  const bounded = async <T>(op: () => Promise<T>): Promise<T> => withTimeout(op(), IDB_OP_TIMEOUT_MS);
  return {
    kind: 'indexeddb',
    get: async (key) => {
      const v = await bounded(() => idbGet<unknown>(key, store));
      return typeof v === 'string' ? v : undefined;
    },
    set: (key, value) => bounded(() => idbSet(key, value, store)),
    del: (key) => bounded(() => idbDel(key, store)),
    keys: async (prefix) => {
      const all = await bounded(() => idbKeys(store));
      return all.filter((k): k is string => typeof k === 'string' && k.startsWith(prefix));
    },
  };
}

/** IndexedDB if it works, or if it still serves the user's document even though writes fail
 *  (disk full) or hang: staying on it keeps one copy of the truth, and failed saves surface as the
 *  save-error banner. Falling back would open an empty store and split the data in two. */
async function openIndexedDB(): Promise<KVStore | null> {
  for (const ms of [PROBE_TIMEOUT_MS, PROBE_RETRY_TIMEOUT_MS]) {
    // A fresh store per attempt: a second indexedDB.open() gets past Safari's hung first open.
    const store = indexedDbKV();
    if (!store) return null;
    const [probed, served] = await Promise.all([probe(store, ms), servesDocument(store, ms)]);
    if (probed === 'ok' || served) {
      writeMarker();
      return store;
    }
    // A definite refusal will not change by waiting longer; only a timeout earns the retry.
    if (probed === 'failed') return null;
  }
  return null;
}

/** Accessing window.localStorage itself throws when site data is blocked. */
function localStorageOrNull(): Storage | null {
  try {
    return typeof localStorage === 'undefined' ? null : localStorage;
  } catch {
    return null;
  }
}

function localStorageKV(): KVStore | null {
  const ls = localStorageOrNull();
  if (!ls) return null;
  return {
    kind: 'localstorage',
    get: async (key) => ls.getItem(key) ?? undefined,
    set: async (key, value) => ls.setItem(key, value),
    del: async (key) => ls.removeItem(key),
    keys: async (prefix) => {
      const out: string[] = [];
      for (let i = 0; i < ls.length; i++) {
        const k = ls.key(i);
        if (k !== null && k.startsWith(prefix)) out.push(k);
      }
      return out;
    },
  };
}

/** localStorage as a store, without the probe: what a launch that fell back to it may have left
 *  there, for persistence to move into IndexedDB or delete. Null when site data is blocked. */
export function legacyLocalStore(): KVStore | null {
  return localStorageKV();
}

/** Probe IndexedDB via idb-keyval (write/read/delete a probe key, 1500 ms timeout, one retry at
 *  5000 ms after a timeout), then localStorage (same probe), then memory. */
export async function openKV(): Promise<KVStore> {
  const idb = await openIndexedDB();
  if (idb) return idb;
  const ls = localStorageKV();
  if (ls && (await probe(ls, PROBE_TIMEOUT_MS)) === 'ok') return ls;
  return memoryKV();
}

function writeMarker(): void {
  try {
    localStorageOrNull()?.setItem(MARKER_KEY, 'indexeddb');
  } catch {
    // Blocked or full localStorage: only the first-run guard is lost.
  }
}

/** True when an earlier launch stored this origin's data in IndexedDB (localStorage 'nep:kv'). */
export function dataLivesInIndexedDB(): boolean {
  try {
    return localStorageOrNull()?.getItem(MARKER_KEY) === 'indexeddb';
  } catch {
    return false;
  }
}

/** Calls `cb` when another tab sets or removes the IndexedDB marker or the real document in
 *  localStorage, or clears it: what a session on the localStorage store watches to learn that its
 *  data was moved into IndexedDB. The 'storage' event never reaches the tab that made the change.
 *  Returns an unsubscribe. */
export function onLocalDataChange(cb: () => void): () => void {
  if (typeof window === 'undefined') return () => {};
  const listener = (e: StorageEvent) => {
    // sessionStorage changes fire the same event.
    if (e.storageArea !== null && e.storageArea !== localStorageOrNull()) return;
    if (e.key === null || e.key === MARKER_KEY || e.key === REAL_DATA_KEY) cb();
  };
  window.addEventListener('storage', listener);
  return () => window.removeEventListener('storage', listener);
}

export function memoryKV(initial?: Record<string, string>): KVStore {
  const map = new Map<string, string>(Object.entries(initial ?? {}));
  return {
    kind: 'memory',
    get: async (key) => map.get(key),
    set: async (key, value) => {
      map.set(key, value);
    },
    del: async (key) => {
      map.delete(key);
    },
    keys: async (prefix) => [...map.keys()].filter((k) => k.startsWith(prefix)),
  };
}

/** First-paint theme, synchronous, try/catch. Key 'nep:theme'. */
export function readThemeHint(): 'system' | 'light' | 'dark' {
  try {
    const v = localStorageOrNull()?.getItem(THEME_KEY);
    return v === 'light' || v === 'dark' ? v : 'system';
  } catch {
    return 'system';
  }
}

export function writeThemeHint(theme: 'system' | 'light' | 'dark'): void {
  try {
    const ls = localStorageOrNull();
    if (!ls) return;
    if (theme === 'system') ls.removeItem(THEME_KEY);
    else ls.setItem(THEME_KEY, theme);
  } catch {
    // Private mode or blocked storage: the theme still applies for this session.
  }
}
