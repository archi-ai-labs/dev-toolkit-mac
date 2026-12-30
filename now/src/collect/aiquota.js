import path from 'node:path';
import { DATA_DIR } from '../config.js';
import { writeAtomic } from '../lib/atomic.js';
import { readSnapshot } from '../lib/snapshot.js';
import { readAgy } from './agycli.js';
import { readCodex } from './codex.js';
import { windowOf } from './quota.js';

/**
 * The quota of the AIs beside Claude, for the quota card of the overview (`GET /api/quotas`).
 *
 * Gemini and Codex are read through their own command line tools, which cost seconds and a couple of hundred MB. So they
 * are asked only by this endpoint, which only a page on screen calls: never by the scan and never for the menu bar.
 * One question at a time for each, a time limit, and no new one while the last answer is young.
 */
const MIN = 60_000;
export const FRESH_MS = 5 * MIN;
export const OLD_MS = 15 * MIN;
/** How long to leave a tool alone after it gave no number. Shorter where the person is likely fixing it right now. */
const WAIT_MS = { 'not-installed': MIN, 'signed-out': 2 * MIN, offline: MIN, 'api-key': 30 * MIN, 'old-tool': 6 * 60 * MIN, changed: 30 * MIN };
/** After these the last number belongs to nobody who is here. */
const GONE = new Set(['not-installed', 'signed-out', 'api-key']);

/** Keeps the last answer of one tool. `ask` starts a reading when one is due and returns at once; `view` says what is known. */
export function keeper(read, file, { clock = Date.now } = {}) {
  let snap = null;
  let reason = null;
  let nextAt = 0;
  let running = null;
  let loaded = null;
  const readNow = async () => {
    const r = await Promise.resolve().then(read).catch(() => ({ ok: false, reason: 'failed' }));
    const now = clock();
    if (r.ok) {
      snap = { at: now, body: { windows: r.windows } };
      reason = null;
      nextAt = now + FRESH_MS;
      await writeAtomic(file, JSON.stringify(snap)).catch(() => {});
      return;
    }
    reason = r.reason;
    nextAt = now + (WAIT_MS[reason] ?? 5 * MIN);
    if (GONE.has(reason)) snap = null;
  };
  return {
    async ask() {
      loaded ??= readSnapshot(file).then((s) => {
        if (!Array.isArray(s?.body?.windows)) return;
        snap = s;
        nextAt = s.at + FRESH_MS;
      });
      await loaded;
      if (running || clock() < nextAt) return;
      running = readNow().finally(() => { running = null; });
    },
    view: () => ({ at: snap?.at ?? null, windows: snap?.body.windows ?? null, reason, reading: running != null || (!snap && !reason) }),
    settled: () => running ?? Promise.resolve(),
  };
}

const gemini = keeper(readAgy, path.join(DATA_DIR, 'gemini-quota.json'));
const codex = keeper(readCodex, path.join(DATA_DIR, 'codex-quota.json'));

/** One provider: windows as `quota.js` makes them, or a wait, or a reason. Past OLD_MS the page says how old the number is. */
const view = (src, now) => {
  const windows = (src.windows ?? []).map((w) => windowOf(w.used, w.resetsAt, now, w.windowMs)).filter(Boolean).sort((a, b) => a.windowMs - b.windowMs);
  return { at: src.at, stale: src.at != null && now - src.at > OLD_MS, reason: windows.length ? null : src.reason, reading: !windows.length && src.reading, windows };
};

/** The Antigravity app tells the same Gemini number, and its own group shows it: never twice. */
const inApp = (app) => !!app?.ok && !!app.groups?.some((g) => g.key === 'gemini');

/** Pure: what is known in, the providers to draw out, with windows in the shape of `quota.js`. */
export function providersOf({ state, gemini: g, codex: c, now = Date.now() }) {
  return [...(inApp(state?.agQuota) ? [] : [{ id: 'gemini', name: 'Gemini', ...view(g, now) }]), { id: 'codex', name: 'Codex', ...view(c, now) }];
}

export async function aiQuotas({ state }) {
  await Promise.all([inApp(state?.agQuota) ? null : gemini.ask(), codex.ask()]);
  return { ok: true, providers: providersOf({ state, gemini: gemini.view(), codex: codex.view() }) };
}
