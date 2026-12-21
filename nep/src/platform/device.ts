import { isNative } from './env';

// Small device adapters with a web implementation and a no-op fallback.

const hasNavigator = () => typeof navigator !== 'undefined';
const hasDocument = () => typeof document !== 'undefined';

/** navigator.vibrate?.(10) when enabled. */
export function tap(enabled: boolean): void {
  if (!enabled || !hasNavigator()) return;
  try {
    navigator.vibrate?.(10);
  } catch {
    // Some browsers throw when vibration is blocked by policy; a missed buzz is harmless.
  }
}

/** Duck-typed: DOMException is not an Error subclass in every engine. */
const isAbort = (e: unknown) => typeof e === 'object' && e !== null && (e as { name?: unknown }).name === 'AbortError';

/** Web Share with files when available, else <a download> with a Blob URL. */
export function exportJsonFile(filename: string, json: string): Promise<'shared' | 'downloaded' | 'cancelled'> {
  return exportFile(filename, json, 'application/json');
}

/** A text file through the share sheet when the browser can share files (so a calendar file can go
 *  straight to Lịch), else a download. */
export async function exportFile(filename: string, text: string, type: string): Promise<'shared' | 'downloaded' | 'cancelled'> {
  if (hasNavigator() && typeof File === 'function' && typeof navigator.share === 'function') {
    const file = new File([text], filename, { type });
    const shareable = (() => {
      try {
        return navigator.canShare?.({ files: [file] }) === true;
      } catch {
        return false;
      }
    })();
    if (shareable) {
      try {
        await navigator.share({ files: [file], title: filename });
        return 'shared';
      } catch (e) {
        if (isAbort(e)) return 'cancelled';
        // NotAllowedError (activation expired) or a share target failure: fall back to a download.
      }
    }
  }
  downloadBlob(filename, new Blob([text], { type }));
  return 'downloaded';
}

function downloadBlob(filename: string, blob: Blob): void {
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = filename;
  a.rel = 'noopener';
  a.style.display = 'none';
  document.body.append(a);
  a.click();
  a.remove();
  // Revoking synchronously cancels the download in some browsers.
  setTimeout(() => URL.revokeObjectURL(url), 10_000);
}

/** The file as text. A file over `maxBytes` is refused without being read: the size is known from
 *  the picker, while reading it whole is what exhausts memory. */
export function readFileText(file: File, maxBytes: number): Promise<string> {
  if (file.size > maxBytes) return Promise.reject(new Error('file too large'));
  if (typeof file.text === 'function') return file.text();
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(typeof reader.result === 'string' ? reader.result : '');
    reader.onerror = () => reject(reader.error ?? new Error('read failed'));
    reader.readAsText(file);
  });
}

/** visibilitychange -> hidden and pagehide. Returns an unsubscribe function. */
export function onHide(cb: () => void): () => void {
  if (!hasDocument()) return () => {};
  const onVisibility = () => {
    if (document.visibilityState === 'hidden') cb();
  };
  const onPageHide = () => cb();
  document.addEventListener('visibilitychange', onVisibility);
  window.addEventListener('pagehide', onPageHide);
  return () => {
    document.removeEventListener('visibilitychange', onVisibility);
    window.removeEventListener('pagehide', onPageHide);
  };
}

/** visibilitychange -> visible (and a back/forward-cache restore). Returns an unsubscribe function. */
export function onResume(cb: () => void): () => void {
  if (!hasDocument()) return () => {};
  const onVisibility = () => {
    if (document.visibilityState === 'visible') cb();
  };
  const onPageShow = (e: PageTransitionEvent) => {
    if (e.persisted) cb();
  };
  document.addEventListener('visibilitychange', onVisibility);
  window.addEventListener('pageshow', onPageShow);
  return () => {
    document.removeEventListener('visibilitychange', onVisibility);
    window.removeEventListener('pageshow', onPageShow);
  };
}

let persistRequest: Promise<boolean> | null = null;

/** navigator.storage?.persist?.() once per session. */
export function requestPersist(): Promise<boolean> {
  persistRequest ??= (async () => {
    try {
      const storage = hasNavigator() ? navigator.storage : undefined;
      if (!storage?.persist) return false;
      if (await storage.persisted?.()) return true;
      return await storage.persist();
    } catch {
      return false;
    }
  })();
  return persistRequest;
}

let swRegistration: ServiceWorkerRegistration | undefined;
let swStarted = false;

/** Registers the PWA service worker (web only, never native). onNeedRefresh receives a reload function. */
export function registerServiceWorker(onNeedRefresh: (reload: () => void) => void): void {
  if (swStarted || isNative() || !hasNavigator() || !('serviceWorker' in navigator)) return;
  swStarted = true;
  import('virtual:pwa-register')
    .then(({ registerSW }) => {
      const updateSW = registerSW({
        immediate: true,
        onNeedRefresh: () => onNeedRefresh(() => void updateSW()),
        onRegisteredSW: (_url, registration) => {
          swRegistration = registration;
        },
      });
    })
    .catch(() => {
      // No service worker (dev server, unsupported browser): the app works the same, just not offline.
    });
}

/** Asks the browser to look for a newer service worker now (read-only state); onNeedRefresh fires if one installs. */
export function checkForAppUpdate(): void {
  swRegistration?.update().catch(() => {});
}

export function reloadPage(): void {
  if (typeof location !== 'undefined') location.reload();
}

/** Current route hash, e.g. '#/new/behavior'. */
export function currentHash(): string {
  return typeof location === 'undefined' ? '' : location.hash;
}

export function onHashChange(cb: () => void): () => void {
  if (typeof window === 'undefined') return () => {};
  window.addEventListener('hashchange', cb);
  return () => window.removeEventListener('hashchange', cb);
}

// One channel object both posts and listens: a BroadcastChannel never receives its own messages,
// but a second object in the same tab would.
const CHANNEL_NAME = 'nep';
type RevListener = (rev: number, profile: string) => void;
let channel: BroadcastChannel | null = null;
const revListeners = new Set<RevListener>();

function openChannel(): BroadcastChannel | null {
  if (channel) return channel;
  if (typeof BroadcastChannel !== 'function') return null;
  try {
    channel = new BroadcastChannel(CHANNEL_NAME);
  } catch {
    return null;
  }
  channel.onmessage = (e: MessageEvent<unknown>) => {
    const msg = e.data as { type?: unknown; rev?: unknown; profile?: unknown } | null;
    if (!msg || msg.type !== 'rev' || typeof msg.rev !== 'number' || typeof msg.profile !== 'string') return;
    const { rev, profile } = msg;
    revListeners.forEach((l) => l(rev, profile));
  };
  return channel;
}

/** A revision told by the host app (platform/host.ts), handled like one from another tab. */
export function emitRemoteRev(rev: number, profile: string): void {
  revListeners.forEach((l) => l(rev, profile));
}

/** Cross-tab: post and receive data revisions on BroadcastChannel('nep'). Returns an unsubscribe. */
export function broadcastRev(rev: number, profile: string): void {
  try {
    openChannel()?.postMessage({ type: 'rev', rev, profile });
  } catch {
    // A closed or unsupported channel only costs cross-tab freshness; resume re-reads storage anyway.
  }
}

export function onRemoteRev(cb: (rev: number, profile: string) => void): () => void {
  revListeners.add(cb);
  openChannel();
  return () => {
    revListeners.delete(cb);
    if (revListeners.size === 0 && channel) {
      channel.close();
      channel = null;
    }
  };
}

/** Share plain text (the habit contract): Web Share with text, then navigator.clipboard.writeText,
 *  else 'unavailable'. SPEC §13.8. A dismissed share sheet is 'cancelled' and copies nothing: the
 *  user chose not to send it. Nothing leaves the device except through the system share sheet. */
export async function shareText(
  title: string,
  text: string,
): Promise<'shared' | 'copied' | 'cancelled' | 'unavailable'> {
  if (!hasNavigator()) return 'unavailable';
  if (typeof navigator.share === 'function') {
    const data: ShareData = { title, text };
    const shareable = (() => {
      try {
        return navigator.canShare ? navigator.canShare(data) : true;
      } catch {
        return false;
      }
    })();
    if (shareable) {
      try {
        await navigator.share(data);
        return 'shared';
      } catch (e) {
        if (isAbort(e)) return 'cancelled';
        // NotAllowedError (activation expired) or a share target failure: try the clipboard.
      }
    }
  }
  const clipboard = navigator.clipboard as Clipboard | undefined;
  if (typeof clipboard?.writeText === 'function') {
    try {
      await clipboard.writeText(text);
      return 'copied';
    } catch {
      // Clipboard access denied (no focus, permissions policy): the user copies the card by hand.
    }
  }
  return 'unavailable';
}
