/**
 * AI usage for agents, from NOW's own numbers: tokens and estimated cost from Claude Code's transcripts, and the
 * plan limits as last read for the dashboard or the menu bar. Asking here never reads a credential or calls out.
 */
import { collectQuota } from '../src/collect/quota.js';
import { collectUsage } from '../src/collect/usage.js';

const money = (v) => Math.round(v * 100) / 100;
const totals = (t) => ({ requests: t.msgs, in: t.inTok, out: t.out, cacheWrite: t.cw5 + t.cw1, cacheRead: t.cr, usd: money(t.cost) });
const window = (w) => (w ? { usedPct: Math.round(w.used), ...(w.resetsAt ? { resets: new Date(w.resetsAt).toISOString() } : {}) } : null);

export function summary(usage, quota, detail = false) {
  if (!usage?.ok) return { error: 'Usage could not be read on this Mac.' };
  const out = { today: totals(usage.today), week: totals(usage.d7), costNote: 'usd is an estimate from public API prices' };
  out.limits = quota?.ok
    ? { fiveHour: window(quota.fiveHour), sevenDay: window(quota.sevenDay) }
    : 'not read recently; open NOW in Dev Buddy';
  if (detail) {
    out.month = totals(usage.d30);
    // A model's name and its numbers only: no projects, folders, tools or sessions.
    out.models = (usage.models ?? []).slice(0, 5).map((m) => ({ model: String(m.key ?? m.name), out: m.out, usd: money(m.cost ?? 0) }));
  }
  return out;
}

export async function readUsage(detail) {
  const [usage, quota] = await Promise.all([
    collectUsage().catch(() => null),
    collectQuota({ watched: false }).catch(() => null),
  ]);
  return summary(usage, quota, detail);
}
