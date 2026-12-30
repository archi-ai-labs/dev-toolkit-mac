import { askTool, findTool, whyNot } from '../lib/tool.js';

/**
 * Gemini's quota from Antigravity's command line tool, for a Mac without the Antigravity app (`agquota.js` asks the app).
 *
 * `agy usage --json` answers in about 4 seconds, takes no turn and no tokens, and holds 215 MB while it runs (measured
 * 2026-12-30, agy 1.6.4). It has its own sign-in; nothing of it is read here.
 *
 * `remaining_fraction` is what is LEFT. The answer has two pools: `gemini-*`, and `3p-*` for the Claude and GPT models
 * inside Antigravity. The second is left out: beside the person's own Claude plan it would read as that plan.
 */
const WINDOWS = { '5h': 5 * 3600_000, weekly: 7 * 86400_000 };

export function parseAgy(text) {
  let body;
  try {
    body = JSON.parse(text);
  } catch {
    return { ok: false, reason: 'changed' };
  }
  // A version that takes "usage" for a question would spend quota to answer it: never ask that one again soon.
  if (body?.num_turns > 0) return { ok: false, reason: 'old-tool' };
  const groups = body?.command?.data?.groups;
  if (!Array.isArray(groups)) return { ok: false, reason: 'changed' };
  const mine = groups.flatMap((g) => (Array.isArray(g?.buckets) ? g.buckets : [])).filter((b) => String(b?.id).startsWith('gemini-'));
  const windows = mine.map((b) => {
    const left = b.remaining_fraction;
    const resetsAt = Date.parse(b.reset_time);
    if (typeof left !== 'number' || !(left >= 0 && left <= 1) || !WINDOWS[b.window]) return null;
    return { windowMs: WINDOWS[b.window], used: (1 - left) * 100, resetsAt: Number.isFinite(resetsAt) ? resetsAt : null };
  });
  // One bucket that cannot be read may be the one that has run out: better no number than the comfortable one.
  if (!windows.length || windows.includes(null)) return { ok: false, reason: 'changed' };
  return { ok: true, windows };
}

export async function readAgy({ tool = null, timeoutMs = 20_000 } = {}) {
  const cmd = tool ?? (await findTool('agy'));
  if (!cmd) return { ok: false, reason: 'not-installed' };
  const r = await askTool(cmd, ['usage', '--json'], { timeoutMs });
  return r.out.trim() && !r.timedOut && !r.failed ? parseAgy(r.out) : { ok: false, reason: whyNot(r) };
}
