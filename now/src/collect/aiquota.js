import path from 'node:path';
import { DATA_DIR } from '../config.js';
import { tIn } from '../../public/lib/i18n.js';
import { writeAtomic } from '../lib/atomic.js';
import { readSnapshot } from '../lib/snapshot.js';
import { readAgy } from './agycli.js';
import { readCodex } from './codex.js';
import { forecastOf } from './quota.js';

/**
 * One row per AI: what is LEFT and when it refreshes, or why there is no number (`GET /api/quotas`).
 *
 * Everywhere else in NOW the lead number is what is spent (docs/QUOTA.md, "One view leads with what is left").
 *
 * Gemini and Codex are read through their own command line tools, which cost seconds and a couple of hundred MB. So they
 * are asked only by this endpoint, which only a page on screen calls: never by the scan and never for the menu bar.
 * One question at a time for each, a time limit, and no new one while the last answer is young.
 */
const MIN = 60_000;
const DAY = 86400_000;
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

/**
 * The same verdict as `quotaLv` on Dev Buddy's page and `Level.quota` in the app (test/aiquota.test.js compares them):
 * by pace, so 85% used on the last day is on time. A window shorter than a day has no such pace, only its percent.
 */
export function levelOf(w) {
  if (w.used >= 100) return 'bad';
  const f = w.forecast;
  if (!f?.known || w.windowMs < DAY) return w.used >= 80 ? 'warn' : 'ok';
  if (!f.willExhaust || f.exhaustInMs == null) return 'ok';
  return f.exhaustInMs < DAY && f.leftMs - f.exhaustInMs > 0.06 * w.windowMs ? 'bad' : 'warn';
}

/** Whole percents that never call something left "0%" nor something used "100%"; the two always add up to 100. */
export function leftOf(used) {
  const left = 100 - used;
  return left <= 0 ? 0 : left >= 100 ? 100 : Math.max(1, Math.min(99, Math.round(left)));
}

const CLAUDE_WHY = { 'no-auth': 'signed-out', 'login-expired': 'signed-out', missing: 'signed-out', 'token-expired': 'expired', network: 'offline', timeout: 'timeout', http: 'refused', broken: 'changed', empty: 'empty' };
const APP_WHY = { 'not-running': 'open-app', 'no-port': 'open-app', locked: 'locked', network: 'offline', timeout: 'timeout', http: 'refused' };

function claudeOf(q) {
  if (!q || (!q.ok && (q.degraded ?? q.reason) === 'idle')) return { reading: true };
  const reason = q.degraded ?? (q.ok ? null : q.reason);
  return { at: q.at ?? null, windows: q.ok ? [q.fiveHour, q.sevenDay].filter(Boolean) : null, reason: reason ? (CLAUDE_WHY[reason] ?? 'failed') : null };
}

/** The Antigravity app and its command line tool tell the same number: the newer one counts. */
function geminiOf(app, cli) {
  const windows = app?.ok ? app.groups?.filter((g) => g.key === 'gemini').flatMap((g) => g.buckets).filter((b) => b.windowMs) : null;
  if (windows?.length && !(cli.windows && cli.at > app.at)) return { at: app.at, windows, reason: app.stale ? (APP_WHY[app.degraded] ?? null) : null, reading: cli.reading && app.stale };
  if (cli.reason === 'not-installed' && app && !app.ok && app.reason !== 'not-installed') return { reason: APP_WHY[app.reason] ?? 'failed' };
  return cli;
}

function rowOf(id, name, src, now, t) {
  const windows = (src.windows ?? [])
    .filter((w) => w.resetsAt == null || w.resetsAt > now) // past its refresh the number is about a window that is gone
    .map((w) => ({ ...w, forecast: w.forecast ?? forecastOf(w.used, w.resetsAt, w.windowMs, now) }))
    .sort((a, b) => b.used - a.used || b.windowMs - a.windowMs)
    .map((w) => {
      const left = leftOf(w.used);
      const level = levelOf(w);
      return {
        name: t('aq.window', { m: Math.round(w.windowMs / MIN) }),
        left,
        used: 100 - left,
        level,
        again: w.resetsAt == null ? null : t('aq.again', { in: t('dt.span', spanOf(w.resetsAt - now)) }),
        // For the picture: equal parts (days, hours) and how much of the window's time is left.
        parts: partsOf(w.windowMs),
        time: w.resetsAt == null || !w.windowMs ? null : Math.max(0, Math.min(100, Math.round(((w.resetsAt - now) / w.windowMs) * 100))),
        in: w.resetsAt == null ? null : t('dt.span', roughly(w.resetsAt - now)),
        soon: w.resetsAt == null ? null : t('aq.soon', { in: t('dt.span', roughly(w.resetsAt - now)) }),
        out: level !== 'ok' && left > 0 && w.windowMs >= DAY && w.forecast?.exhaustInMs != null ? t('aq.out', { in: t('dt.span', roughly(w.forecast.exhaustInMs)) }) : null,
      };
    });
  const age = src.at == null ? null : now - src.at;
  const rolled = !windows.length && !!src.windows?.length && !src.reason;
  const reason = rolled ? 'rolled' : src.reason ?? (windows.length || src.reading ? null : 'empty');
  return {
    id,
    name,
    state: windows.length ? 'ok' : src.reading ? 'loading' : 'none',
    windows,
    reading: !!src.reading,
    reason,
    why: reason ? t(`aq.why.${reason}`, { name }) : null,
    old: windows.length && age > OLD_MS ? t('aq.old', { ago: t('dt.span', roughly(age)) }) : null,
  };
}

const partsOf = (ms) => {
  const n = ms / (ms >= DAY ? DAY : 60 * MIN);
  return Number.isInteger(n) && n <= 12 ? n : 1;
};

const spanOf = (ms) => {
  const m = Math.max(1, Math.floor(ms / MIN));
  return { d: Math.floor(m / 1440), h: Math.floor((m % 1440) / 60), m: m % 60 };
};
/** Only the largest unit: for a narrow place, and where the number is an estimate anyway. */
const roughly = (ms) => {
  const s = spanOf(ms);
  return s.d ? { d: s.d, h: 0, m: 0 } : s.h ? { d: 0, h: s.h, m: 0 } : s;
};

/** Pure: everything known in, the rows to draw out. `state` is the last scan, null before the first. */
export function rowsOf({ state, gemini: g, codex: c, now = Date.now(), lang = 'vi' }) {
  const t = (key, params) => tIn(lang === 'en' ? 'en' : 'vi', key, params);
  return [
    rowOf('claude', 'Claude', claudeOf(state?.quota), now, t),
    rowOf('gemini', 'Gemini', geminiOf(state?.agQuota, g), now, t),
    rowOf('codex', 'Codex', c, now, t),
  ];
}

export async function aiQuotas({ state, lang }) {
  const app = state?.agQuota;
  await Promise.all([app?.ok && !app.stale ? null : gemini.ask(), codex.ask()]);
  return { ok: true, rows: rowsOf({ state, gemini: gemini.view(), codex: codex.view(), lang }) };
}
