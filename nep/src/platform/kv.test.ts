import { createStore, set as idbSet } from 'idb-keyval';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  dataLivesInIndexedDB,
  legacyLocalStore,
  memoryKV,
  onLocalDataChange,
  openKV,
  readThemeHint,
  writeThemeHint,
  type KVStore,
} from './kv';

// Fault injection for idb-keyval writes; reads and everything else stay real (fake-indexeddb).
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

// fake-indexeddb is installed globally by src/test/setup.ts.

async function clearAll(kv: KVStore) {
  for (const k of await kv.keys('')) await kv.del(k);
}

beforeEach(() => {
  localStorage.clear();
  idbControl.set = 'ok';
});

afterEach(() => {
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
  vi.useRealTimers();
});

describe('openKV', () => {
  it('uses IndexedDB when the probe succeeds and leaves no probe key behind', async () => {
    const kv = await openKV();
    expect(kv.kind).toBe('indexeddb');
    expect(await kv.keys('nep:probe')).toEqual([]);
    await clearAll(kv);
  });

  it('round-trips strings and filters keys by prefix on IndexedDB', async () => {
    const kv = await openKV();
    await kv.set('nep:data:real', '{"rev":1}');
    await kv.set('nep:backup:corrupt:2026-10-22T00:00:00.000Z', 'raw');
    await kv.set('other', 'x');
    expect(await kv.get('nep:data:real')).toBe('{"rev":1}');
    expect(await kv.get('missing')).toBeUndefined();
    expect((await kv.keys('nep:')).sort()).toEqual(['nep:backup:corrupt:2026-10-22T00:00:00.000Z', 'nep:data:real']);
    expect(await kv.keys('nep:backup:')).toEqual(['nep:backup:corrupt:2026-10-22T00:00:00.000Z']);
    await kv.del('nep:data:real');
    expect(await kv.get('nep:data:real')).toBeUndefined();
    await clearAll(kv);
  });

  it('reads only strings back from IndexedDB', async () => {
    const kv = await openKV();
    await idbSet('nep:data:real', { rev: 1 }, createStore('nep', 'kv'));
    expect(await kv.get('nep:data:real')).toBeUndefined();
    await clearAll(kv);
  });

  it('falls back to localStorage when IndexedDB is missing', async () => {
    vi.stubGlobal('indexedDB', undefined);
    const kv = await openKV();
    expect(kv.kind).toBe('localstorage');
    await kv.set('nep:data:real', 'v');
    expect(localStorage.getItem('nep:data:real')).toBe('v');
    expect(localStorage.getItem('nep:probe')).toBeNull();
  });

  it('falls back to localStorage when opening IndexedDB throws', async () => {
    vi.stubGlobal('indexedDB', {
      open: () => {
        throw new Error('SecurityError');
      },
    });
    expect((await openKV()).kind).toBe('localstorage');
  });

  it('falls back to localStorage when IndexedDB answers neither within 1500 ms nor on a 5000 ms retry', async () => {
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
    const open = vi.fn(() => ({}));
    vi.stubGlobal('indexedDB', { open });
    let settled: KVStore | undefined;
    const pending = openKV().then((kv) => (settled = kv));
    await vi.advanceTimersByTimeAsync(1500);
    // The first window passed: a second open is attempted with a longer wait.
    expect(settled).toBeUndefined();
    await vi.advanceTimersByTimeAsync(4999);
    expect(settled).toBeUndefined();
    await vi.advanceTimersByTimeAsync(1);
    await pending;
    expect(settled?.kind).toBe('localstorage');
    expect(open).toHaveBeenCalledTimes(2);
    expect(dataLivesInIndexedDB()).toBe(false);
  });

  it('uses IndexedDB when only the first open hangs', async () => {
    const realIDB = indexedDB;
    let opens = 0;
    vi.stubGlobal('indexedDB', {
      open: (...args: Parameters<IDBFactory['open']>) => (opens++ === 0 ? {} : realIDB.open(...args)),
    });
    const kv = await openKV();
    expect(kv.kind).toBe('indexeddb');
    expect(opens).toBe(2);
    await clearAll(kv);
  });

  it('stays on IndexedDB when it serves the document but refuses writes (disk full)', async () => {
    const first = await openKV();
    await first.set('nep:data:real', '{"rev":40}');
    idbControl.set = 'reject';
    const kv = await openKV();
    // Falling back here would open an empty store and present the user as new.
    expect(kv.kind).toBe('indexeddb');
    expect(await kv.get('nep:data:real')).toBe('{"rev":40}');
    await expect(kv.set('nep:data:real', '{"rev":41}')).rejects.toThrow();
    idbControl.set = 'ok';
    await clearAll(kv);
  });

  it('falls back when IndexedDB refuses writes and holds no document', async () => {
    idbControl.set = 'reject';
    expect((await openKV()).kind).toBe('localstorage');
  });

  it('stays on IndexedDB when writes hang but the document reads, and turns a hung write into an error', async () => {
    const first = await openKV();
    await first.set('nep:data:real', '{"rev":40}');
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
    idbControl.set = 'hang';
    let settled: KVStore | undefined;
    const pending = openKV().then((kv) => (settled = kv));
    await vi.advanceTimersByTimeAsync(1500);
    await pending;
    expect(settled?.kind).toBe('indexeddb');
    const write = settled?.set('nep:data:real', '{"rev":41}');
    const outcome = write?.then(
      () => 'resolved',
      () => 'rejected',
    );
    await vi.advanceTimersByTimeAsync(10_000);
    // A save that never settles would block the save queue; as an error it shows the banner and retries.
    expect(await outcome).toBe('rejected');
    vi.useRealTimers();
    idbControl.set = 'ok';
    await clearAll(first);
  });

  it('falls back to memory when neither IndexedDB nor localStorage can store a value', async () => {
    vi.stubGlobal('indexedDB', undefined);
    vi.spyOn(Storage.prototype, 'setItem').mockImplementation(() => {
      throw new DOMException('quota', 'QuotaExceededError');
    });
    const kv = await openKV();
    expect(kv.kind).toBe('memory');
    await kv.set('nep:data:real', 'v');
    expect(await kv.get('nep:data:real')).toBe('v');
  });

  it('falls back to memory when touching localStorage throws', async () => {
    vi.stubGlobal('indexedDB', undefined);
    // stubGlobal records the original so afterEach restores it; the getter then simulates
    // blocked site data, where merely reading window.localStorage throws.
    vi.stubGlobal('localStorage', undefined);
    Object.defineProperty(globalThis, 'localStorage', {
      configurable: true,
      get() {
        throw new DOMException('blocked', 'SecurityError');
      },
    });
    expect((await openKV()).kind).toBe('memory');
  });
});

describe('IndexedDB marker', () => {
  it('records in localStorage that IndexedDB holds the data', async () => {
    expect(dataLivesInIndexedDB()).toBe(false);
    const kv = await openKV();
    expect(localStorage.getItem('nep:kv')).toBe('indexeddb');
    expect(dataLivesInIndexedDB()).toBe(true);
    await clearAll(kv);
  });

  it('is not written for a localStorage store', async () => {
    vi.stubGlobal('indexedDB', undefined);
    await openKV();
    expect(dataLivesInIndexedDB()).toBe(false);
  });

  it('reads as absent when storage is blocked', () => {
    vi.spyOn(Storage.prototype, 'getItem').mockImplementation(() => {
      throw new DOMException('blocked', 'SecurityError');
    });
    expect(dataLivesInIndexedDB()).toBe(false);
  });
});

describe('onLocalDataChange', () => {
  const fire = (key: string | null, storageArea: Storage | null = localStorage) =>
    window.dispatchEvent(new StorageEvent('storage', { key, storageArea }));

  it("hears another tab change the marker or the real document, or clear localStorage", () => {
    const cb = vi.fn();
    const off = onLocalDataChange(cb);
    fire('nep:kv');
    fire('nep:data:real');
    fire(null);
    expect(cb).toHaveBeenCalledTimes(3);
    off();
    fire('nep:kv');
    expect(cb).toHaveBeenCalledTimes(3);
  });

  it('ignores every other key, and sessionStorage', () => {
    const cb = vi.fn();
    const off = onLocalDataChange(cb);
    for (const key of ['nep:theme', 'nep:draft', 'nep:data:demo', 'nep:backup:corrupt:2026-10-01T00:00:00.000Z']) fire(key);
    fire('nep:kv', sessionStorage);
    expect(cb).not.toHaveBeenCalled();
    off();
  });
});

describe('localStorage store', () => {
  it('lists keys by prefix and reads missing keys as undefined', async () => {
    vi.stubGlobal('indexedDB', undefined);
    const kv = await openKV();
    localStorage.setItem('nep:theme', 'dark');
    await kv.set('nep:data:demo', 'd');
    expect(await kv.keys('nep:data:')).toEqual(['nep:data:demo']);
    expect(await kv.get('nep:data:real')).toBeUndefined();
  });

  it('turns a quota error into a rejected write', async () => {
    vi.stubGlobal('indexedDB', undefined);
    const kv = await openKV();
    vi.spyOn(Storage.prototype, 'setItem').mockImplementation(() => {
      throw new DOMException('quota', 'QuotaExceededError');
    });
    await expect(kv.set('nep:data:real', 'v')).rejects.toThrow();
  });
});

describe('legacyLocalStore', () => {
  it('reads and deletes what a localStorage launch left, without writing a probe', async () => {
    localStorage.setItem('nep:data:real', '{"rev":3}');
    localStorage.setItem('nep:theme', 'dark');
    const setItem = vi.spyOn(Storage.prototype, 'setItem');
    const ls = legacyLocalStore();
    expect(ls?.kind).toBe('localstorage');
    expect(await ls?.get('nep:data:real')).toBe('{"rev":3}');
    expect(await ls?.keys('nep:data:')).toEqual(['nep:data:real']);
    await ls?.del('nep:data:real');
    expect(localStorage.getItem('nep:data:real')).toBeNull();
    expect(localStorage.getItem('nep:theme')).toBe('dark');
    expect(setItem).not.toHaveBeenCalled();
  });

  it('is null when touching localStorage throws', () => {
    vi.stubGlobal('localStorage', undefined);
    Object.defineProperty(globalThis, 'localStorage', {
      configurable: true,
      get() {
        throw new DOMException('blocked', 'SecurityError');
      },
    });
    expect(legacyLocalStore()).toBeNull();
  });
});

describe('memoryKV', () => {
  it('starts from the initial record and filters keys by prefix', async () => {
    const kv = memoryKV({ 'nep:a': '1', 'x:b': '2' });
    expect(kv.kind).toBe('memory');
    expect(await kv.get('nep:a')).toBe('1');
    expect(await kv.keys('nep:')).toEqual(['nep:a']);
    await kv.set('nep:c', '3');
    await kv.del('nep:a');
    expect(await kv.keys('nep:')).toEqual(['nep:c']);
  });

  it('keeps separate stores separate', async () => {
    const a = memoryKV();
    const b = memoryKV();
    await a.set('k', 'v');
    expect(await b.get('k')).toBeUndefined();
  });
});

describe('theme hint', () => {
  it('writes and reads nep:theme, with system as the absence of a value', () => {
    expect(readThemeHint()).toBe('system');
    writeThemeHint('dark');
    expect(localStorage.getItem('nep:theme')).toBe('dark');
    expect(readThemeHint()).toBe('dark');
    writeThemeHint('light');
    expect(readThemeHint()).toBe('light');
    writeThemeHint('system');
    expect(localStorage.getItem('nep:theme')).toBeNull();
    expect(readThemeHint()).toBe('system');
  });

  it('treats unknown values as system', () => {
    localStorage.setItem('nep:theme', 'sepia');
    expect(readThemeHint()).toBe('system');
  });

  it('never throws when storage is blocked', () => {
    vi.spyOn(Storage.prototype, 'getItem').mockImplementation(() => {
      throw new DOMException('blocked', 'SecurityError');
    });
    vi.spyOn(Storage.prototype, 'setItem').mockImplementation(() => {
      throw new DOMException('blocked', 'SecurityError');
    });
    expect(readThemeHint()).toBe('system');
    expect(() => writeThemeHint('dark')).not.toThrow();
  });
});
