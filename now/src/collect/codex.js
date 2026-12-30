import { askTool, findTool, whyNot } from '../lib/tool.js';

/**
 * Codex's quota, asked of the person's own `codex` command.
 *
 * NOT TRIED WITH A REAL ACCOUNT. Written from the documentation (https://learn.chatgpt.com/docs/app-server.md, read
 * 2026-12-30) and tested with made-up answers: the Mac it was written on has no Codex.
 *
 * `codex app-server` speaks JSON-RPC, one message a line, without the "jsonrpc" field. `usedPercent` is what is USED,
 * `resetsAt` is in seconds, and which window is which is told by its length alone: 300 minutes, 10080 minutes.
 * No sign-in file is read, and of the account only its kind is looked at.
 */
const ASK = {
  hello: { method: 'initialize', id: 0, params: { clientInfo: { name: 'dev_buddy', title: 'Dev Buddy', version: '1' } } },
  ready: { method: 'initialized', params: {} },
  account: { method: 'account/read', id: 1, params: { refreshToken: false } },
  limits: { method: 'account/rateLimits/read', id: 2 },
};

export function parseCodexLimits(result) {
  const limits = result?.rateLimits;
  if (!limits || typeof limits !== 'object') return { ok: false, reason: 'changed' };
  const windows = [limits.primary, limits.secondary].filter((w) => w != null).map((w) => {
    const { usedPercent: used, windowDurationMins: minutes, resetsAt } = w;
    if (typeof used !== 'number' || !(used >= 0) || !(minutes > 0)) return null;
    return { windowMs: minutes * 60_000, used: Math.min(100, used), resetsAt: typeof resetsAt === 'number' ? resetsAt * 1000 : null };
  });
  if (windows.includes(null)) return { ok: false, reason: 'changed' };
  return windows.length ? { ok: true, windows } : { ok: false, reason: 'empty' };
}

/** One line from the app server: what to send next, or the end of the talk. */
export function codexStep(line, send) {
  let m;
  try {
    m = JSON.parse(line);
  } catch {
    return undefined; // a log line
  }
  const say = (x) => send(JSON.stringify(x));
  if (!m || ![0, 1, 2].includes(m.id) || m.method) return undefined; // news for other clients
  if (m.error) {
    const reason = whyNot({ err: String(m.error.message ?? '') });
    return { ok: false, reason: m.error.code === -32601 ? 'old-tool' : reason };
  }
  if (m.id === 0) {
    say(ASK.ready);
    say(ASK.account);
    return undefined;
  }
  if (m.id === 1) {
    if (!m.result || !('account' in m.result)) return { ok: false, reason: 'changed' };
    if (!m.result.account) return { ok: false, reason: 'signed-out' };
    if (m.result.account.type !== 'chatgpt') return { ok: false, reason: 'api-key' }; // pays by use: there is no quota
    say(ASK.limits);
    return undefined;
  }
  return parseCodexLimits(m.result);
}

export async function readCodex({ tool = null, timeoutMs = 20_000 } = {}) {
  const cmd = tool ?? (await findTool('codex'));
  if (!cmd) return { ok: false, reason: 'not-installed' };
  const r = await askTool(cmd, ['app-server'], { timeoutMs, onLine: codexStep, first: [JSON.stringify(ASK.hello)] });
  return r.answer ?? { ok: false, reason: whyNot(r) };
}
