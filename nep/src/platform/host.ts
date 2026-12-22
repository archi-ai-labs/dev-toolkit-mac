import type { KVStore } from './kv';
import { emitRemoteRev } from './device';

// Nếp inside Dev Buddy (macOS): the page runs in a web view of the app, which keeps the data in a file next to its
// own (Application Support/Dev Tools/nep.json) and lets the buddy's chat change it too. The app hands the page one
// message handler, `nep`, that answers get/set/del/keys, and calls window.nepHost.rev() when the chat changed the
// document, so the page reads it again as it does for another tab. Nothing here runs in a browser.

interface NepHandler {
  postMessage(msg: unknown): Promise<unknown>;
}

function handler(): NepHandler | undefined {
  const w = globalThis as { webkit?: { messageHandlers?: { nep?: NepHandler } } };
  return w.webkit?.messageHandlers?.nep;
}

/** True when the page runs inside Dev Buddy. */
export function inDevBuddy(): boolean {
  return handler() !== undefined;
}

/** The app's file as a KVStore. A refused write rejects, so persistence shows its save error and tries again. */
export function hostKV(): KVStore {
  const h = handler();
  if (!h) throw new Error('not in Dev Buddy');
  const ask = async (msg: Record<string, unknown>): Promise<unknown> => {
    const r = (await h.postMessage(msg)) as { ok?: boolean; value?: unknown; error?: string } | null;
    if (!r || r.ok !== true) throw new Error(r?.error ?? 'host refused');
    return r.value;
  };
  return {
    kind: 'native-file',
    get: async (key) => {
      const v = await ask({ op: 'get', key });
      return typeof v === 'string' ? v : undefined;
    },
    set: async (key, value) => {
      await ask({ op: 'set', key, value });
    },
    del: async (key) => {
      await ask({ op: 'del', key });
    },
    keys: async (prefix) => {
      const v = await ask({ op: 'keys', prefix });
      return Array.isArray(v) ? v.filter((k): k is string => typeof k === 'string') : [];
    },
  };
}

/** Opens the buddy's chat with `words` in its box; nothing is sent. False when the buddy is off, or in a browser. */
export async function askBuddy(words: string): Promise<boolean> {
  try {
    const r = (await handler()?.postMessage({ op: 'ask', value: words })) as { ok?: boolean } | null | undefined;
    return r?.ok === true;
  } catch {
    return false;
  }
}

/** What the app calls on the page. */
export function installHostHooks(): void {
  (globalThis as { nepHost?: unknown }).nepHost = {
    /** The document changed outside the page (the chat): read it again if it is newer. */
    rev: (rev: unknown, profile: unknown) => {
      if (typeof rev === 'number' && typeof profile === 'string') emitRemoteRev(rev, profile);
    },
  };
}
