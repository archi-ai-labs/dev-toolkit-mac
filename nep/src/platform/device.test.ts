import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  broadcastRev,
  exportJsonFile,
  onHide,
  onRemoteRev,
  onResume,
  readFileText,
  registerServiceWorker,
  shareText,
  tap,
} from './device';

/** Defines (or overrides) a navigator member for one test; returns the restore function. */
const stubbed: (() => void)[] = [];
function stubNavigator(name: string, value: unknown) {
  const own = Object.getOwnPropertyDescriptor(navigator, name);
  Object.defineProperty(navigator, name, { configurable: true, writable: true, value });
  stubbed.push(() => {
    if (own) Object.defineProperty(navigator, name, own);
    else delete (navigator as unknown as Record<string, unknown>)[name];
  });
}

afterEach(() => {
  while (stubbed.length) stubbed.pop()?.();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

const until = async (cond: () => boolean, ms = 1000) => {
  const start = Date.now();
  while (!cond()) {
    if (Date.now() - start > ms) throw new Error('timed out');
    await new Promise((r) => setTimeout(r, 5));
  }
};

describe('tap', () => {
  it('vibrates 10 ms only when enabled', () => {
    const vibrate = vi.fn(() => true);
    stubNavigator('vibrate', vibrate);
    tap(false);
    expect(vibrate).not.toHaveBeenCalled();
    tap(true);
    expect(vibrate).toHaveBeenCalledWith(10);
  });

  it('is a no-op without vibration support or when it throws', () => {
    expect(() => tap(true)).not.toThrow();
    stubNavigator('vibrate', () => {
      throw new Error('blocked');
    });
    expect(() => tap(true)).not.toThrow();
  });
});

describe('exportJsonFile', () => {
  function stubDownload() {
    const createObjectURL = vi.fn(() => 'blob:nep/1');
    vi.stubGlobal('URL', Object.assign(URL, { createObjectURL, revokeObjectURL: vi.fn() }));
    const clicked: HTMLAnchorElement[] = [];
    vi.spyOn(HTMLAnchorElement.prototype, 'click').mockImplementation(function (this: HTMLAnchorElement) {
      clicked.push(this);
    });
    return { createObjectURL, clicked };
  }

  it('shares a JSON file when Web Share accepts files', async () => {
    const share = vi.fn(async () => {});
    stubNavigator('canShare', () => true);
    stubNavigator('share', share);
    expect(await exportJsonFile('nep-sao-luu-2026-10-22.json', '{"a":1}')).toBe('shared');
    const payload = share.mock.calls[0] as unknown as [{ files: File[] }];
    const file = payload[0].files[0];
    expect(file?.name).toBe('nep-sao-luu-2026-10-22.json');
    expect(file?.type).toBe('application/json');
    expect(await file?.text()).toBe('{"a":1}');
  });

  it('reports a dismissed share sheet as cancelled and downloads nothing', async () => {
    const { clicked } = stubDownload();
    stubNavigator('canShare', () => true);
    stubNavigator('share', async () => {
      throw new DOMException('dismissed', 'AbortError');
    });
    expect(await exportJsonFile('f.json', '{}')).toBe('cancelled');
    expect(clicked).toHaveLength(0);
  });

  it('falls back to a download when sharing is refused', async () => {
    const { clicked } = stubDownload();
    stubNavigator('canShare', () => true);
    stubNavigator('share', async () => {
      throw new DOMException('no activation', 'NotAllowedError');
    });
    expect(await exportJsonFile('f.json', '{}')).toBe('downloaded');
    expect(clicked).toHaveLength(1);
  });

  it('downloads through an <a download> when Web Share cannot take files', async () => {
    const { createObjectURL, clicked } = stubDownload();
    stubNavigator('canShare', () => false);
    stubNavigator('share', vi.fn());
    expect(await exportJsonFile('nep-sao-luu-2026-10-22.json', '{}')).toBe('downloaded');
    expect(createObjectURL).toHaveBeenCalledTimes(1);
    expect(clicked[0]?.download).toBe('nep-sao-luu-2026-10-22.json');
    expect(clicked[0]?.href).toBe('blob:nep/1');
    expect(document.querySelector('a[download]')).toBeNull();
  });
});

describe('shareText', () => {
  const CARD = 'Thẻ cam kết\nTừ Thứ Bảy, 17 tháng 10, tôi bớt “Xem YouTube trên sofa”.\nKý tên: ________';

  function stubClipboard(writeText: (text: string) => Promise<void> = async () => {}) {
    const spy = vi.fn(writeText);
    stubNavigator('clipboard', { writeText: spy });
    return spy;
  }

  it('opens the share sheet with the title and the text', async () => {
    const share = vi.fn(async () => {});
    const writeText = stubClipboard();
    stubNavigator('canShare', () => true);
    stubNavigator('share', share);
    expect(await shareText('Thẻ cam kết', CARD)).toBe('shared');
    expect(share).toHaveBeenCalledWith({ title: 'Thẻ cam kết', text: CARD });
    expect(writeText).not.toHaveBeenCalled();
  });

  it('shares where canShare does not exist', async () => {
    const share = vi.fn(async () => {});
    stubNavigator('canShare', undefined);
    stubNavigator('share', share);
    expect(await shareText('Thẻ cam kết', CARD)).toBe('shared');
    expect(share).toHaveBeenCalledTimes(1);
  });

  it('reports a dismissed share sheet as cancelled and copies nothing', async () => {
    const writeText = stubClipboard();
    stubNavigator('share', async () => {
      throw new DOMException('dismissed', 'AbortError');
    });
    expect(await shareText('Thẻ cam kết', CARD)).toBe('cancelled');
    expect(writeText).not.toHaveBeenCalled();
  });

  it('copies the text when sharing is refused', async () => {
    const writeText = stubClipboard();
    stubNavigator('share', async () => {
      throw new DOMException('no activation', 'NotAllowedError');
    });
    expect(await shareText('Thẻ cam kết', CARD)).toBe('copied');
    expect(writeText).toHaveBeenCalledWith(CARD);
  });

  it('copies the text when Web Share is missing or cannot take text', async () => {
    const writeText = stubClipboard();
    stubNavigator('share', undefined);
    expect(await shareText('Thẻ cam kết', CARD)).toBe('copied');

    const share = vi.fn(async () => {});
    stubNavigator('share', share);
    stubNavigator('canShare', () => false);
    expect(await shareText('Thẻ cam kết', CARD)).toBe('copied');
    expect(share).not.toHaveBeenCalled();
    expect(writeText).toHaveBeenCalledTimes(2);
  });

  it('is unavailable when neither sharing nor the clipboard works', async () => {
    stubNavigator('share', undefined);
    stubNavigator('clipboard', undefined);
    expect(await shareText('Thẻ cam kết', CARD)).toBe('unavailable');

    stubClipboard(async () => {
      throw new DOMException('denied', 'NotAllowedError');
    });
    expect(await shareText('Thẻ cam kết', CARD)).toBe('unavailable');
  });

  it('treats a canShare that throws as no Web Share', async () => {
    const share = vi.fn(async () => {});
    stubClipboard();
    stubNavigator('share', share);
    stubNavigator('canShare', () => {
      throw new TypeError('bad data');
    });
    expect(await shareText('Thẻ cam kết', CARD)).toBe('copied');
    expect(share).not.toHaveBeenCalled();
  });
});

describe('readFileText', () => {
  it('reads a picked file as text', async () => {
    expect(await readFileText(new File(['{"kind":"nep-backup"}'], 'b.json'), 1024)).toBe('{"kind":"nep-backup"}');
  });

  it('rejects a file over maxBytes without reading it, and reads one right at the cap', async () => {
    const file = new File(['{"kind":"nep-backup"}'], 'b.json');
    const read = vi.spyOn(file, 'text');
    await expect(readFileText(file, file.size - 1)).rejects.toThrow();
    expect(read).not.toHaveBeenCalled();
    expect(await readFileText(file, file.size)).toBe('{"kind":"nep-backup"}');
  });
});

describe('lifecycle', () => {
  function setVisibility(state: 'hidden' | 'visible') {
    Object.defineProperty(document, 'visibilityState', { configurable: true, get: () => state });
    document.dispatchEvent(new Event('visibilitychange'));
  }

  afterEach(() => {
    delete (document as unknown as Record<string, unknown>).visibilityState;
  });

  it('onHide fires on hidden and on pagehide, until unsubscribed', () => {
    const cb = vi.fn();
    const off = onHide(cb);
    setVisibility('visible');
    expect(cb).not.toHaveBeenCalled();
    setVisibility('hidden');
    window.dispatchEvent(new Event('pagehide'));
    expect(cb).toHaveBeenCalledTimes(2);
    off();
    setVisibility('hidden');
    expect(cb).toHaveBeenCalledTimes(2);
  });

  it('onResume fires on visible and on a back/forward-cache restore', () => {
    const cb = vi.fn();
    const off = onResume(cb);
    setVisibility('hidden');
    expect(cb).not.toHaveBeenCalled();
    setVisibility('visible');
    window.dispatchEvent(Object.assign(new Event('pageshow'), { persisted: false }));
    window.dispatchEvent(Object.assign(new Event('pageshow'), { persisted: true }));
    expect(cb).toHaveBeenCalledTimes(2);
    off();
    setVisibility('visible');
    expect(cb).toHaveBeenCalledTimes(2);
  });
});

describe('requestPersist', () => {
  it('asks once per session and skips the prompt when already persisted', async () => {
    vi.resetModules();
    const persist = vi.fn(async () => true);
    stubNavigator('storage', { persisted: async () => false, persist });
    const { requestPersist } = await import('./device');
    expect(await requestPersist()).toBe(true);
    expect(await requestPersist()).toBe(true);
    expect(persist).toHaveBeenCalledTimes(1);

    vi.resetModules();
    const persistAgain = vi.fn(async () => true);
    stubNavigator('storage', { persisted: async () => true, persist: persistAgain });
    const fresh = await import('./device');
    expect(await fresh.requestPersist()).toBe(true);
    expect(persistAgain).not.toHaveBeenCalled();
  });

  it('resolves false without the Storage API', async () => {
    vi.resetModules();
    stubNavigator('storage', undefined);
    const { requestPersist } = await import('./device');
    expect(await requestPersist()).toBe(false);
  });
});

describe('registerServiceWorker', () => {
  it('does nothing where service workers are unavailable', () => {
    const cb = vi.fn();
    expect(() => registerServiceWorker(cb)).not.toThrow();
    expect(cb).not.toHaveBeenCalled();
  });
});

describe('cross-tab revisions', () => {
  it('receives revisions posted by another tab and ignores malformed messages', async () => {
    const got: [number, string][] = [];
    const off = onRemoteRev((rev, profile) => got.push([rev, profile]));
    const otherTab = new BroadcastChannel('nep');
    otherTab.postMessage({ type: 'other' });
    otherTab.postMessage({ type: 'rev', rev: '7', profile: 'real' });
    otherTab.postMessage({ type: 'rev', rev: 7, profile: 'real' });
    await until(() => got.length > 0);
    expect(got).toEqual([[7, 'real']]);
    otherTab.close();
    off();
  });

  it('posts to other tabs but never to itself', async () => {
    const own = vi.fn();
    const off = onRemoteRev(own);
    const otherTab = new BroadcastChannel('nep');
    const seen: unknown[] = [];
    otherTab.onmessage = (e: MessageEvent) => seen.push(e.data);
    broadcastRev(12, 'demo');
    await until(() => seen.length > 0);
    expect(seen).toEqual([{ type: 'rev', rev: 12, profile: 'demo' }]);
    expect(own).not.toHaveBeenCalled();
    otherTab.close();
    off();
  });
});
