import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { parseAgy, readAgy } from '../src/collect/agycli.js';
import { codexStep, parseCodexLimits, readCodex } from '../src/collect/codex.js';
import { FRESH_MS, keeper, providersOf } from '../src/collect/aiquota.js';
import { findTool, whyNot } from '../src/lib/tool.js';
import { devtoolsView } from '../public/lib/devtools-view.js';
import { rawText } from '../public/lib/dom.js';
import { tIn } from '../public/lib/i18n.js';
import { providerPic } from '../public/lib/provider-pic.js';

/* Gemini and Codex beside Claude (src/collect/aiquota.js). Every answer here is made up; the tools are little scripts written on the spot. */
const NOW = Date.parse('2026-12-30T08:00:00Z');
const H = 3600_000;
const DAY = 24 * H;
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'aiquota-'));
test.after(() => fs.rmSync(dir, { recursive: true, force: true }));
let n = 0;
const script = (body, name = `tool${(n += 1)}`) => {
  const file = path.join(dir, name);
  fs.writeFileSync(file, `#!${process.execPath}\n${body}\n`, { mode: 0o755 });
  return file;
};

const bucket = (id, window, left, reset = '2027-01-01T08:00:00Z') => ({ id, name: 'x', window, remaining_fraction: left, reset_time: reset });
const agy = (gemini, third = [bucket('3p-weekly', 'weekly', 0.01)], more = {}) => JSON.stringify({ num_turns: 0, command: { data: { groups: [{ name: 'a', buckets: gemini }, { name: 'b', buckets: third }] } }, ...more });
const used = (r) => r.windows?.map((w) => Math.round(w.used));

test('Gemini: what is left becomes what is used, and the pool for Claude and GPT models stays out', () => {
  const r = parseAgy(agy([bucket('gemini-weekly', 'weekly', 0.77), bucket('gemini-5h', '5h', 1)]));
  assert.deepEqual([r.ok, used(r), r.windows.map((w) => w.windowMs)], [true, [23, 0], [7 * DAY, 5 * H]]);
  assert.deepEqual(used(parseAgy(agy([bucket('gemini-weekly', 'weekly', 0), bucket('gemini-5h', '5h', 1)]))), [100, 0], 'zero is a number, not a gap');
});
test('Gemini: an answer in another shape gives no number instead of a wrong one', () => {
  const bad = ['', 'hello', '{}', '{"command":{"data":{"groups":{}}}}', agy([]), agy([bucket('gemini-weekly', 'monthly', 0.5)]), agy([bucket('gemini-weekly', 'weekly', 77)]), agy([bucket('gemini-weekly', 'weekly', '0.5')]),
    // The bucket that ran out may be the one written without its zero: the other one alone would say "100% left".
    agy([bucket('gemini-weekly', 'weekly', undefined), bucket('gemini-5h', '5h', 1)])];
  for (const text of bad) assert.deepEqual(parseAgy(text), { ok: false, reason: 'changed' }, text);
  assert.equal(parseAgy(agy([bucket('gemini-weekly', 'weekly', 0.5)], [], { num_turns: 1 })).reason, 'old-tool', 'it took the word for a question');
});
test('Gemini: signed out, offline, missing, slow', async () => {
  const say = (text) => script(`console.error(${JSON.stringify(text)}); process.exit(1)`);
  const why = async (tool, ms) => (await readAgy({ tool, timeoutMs: ms })).reason;
  assert.equal(await why(say('Error: Please sign in to view account usage. Launch the CLI without arguments to sign in.')), 'signed-out');
  assert.equal(await why(say('Error: retrieving quota summary: Post "https://example.com/v1": dial tcp 192.0.2.1:443: connect: no route to host')), 'offline');
  assert.equal(await why(say('Error: something else')), 'failed');
  assert.equal(await why(path.join(dir, 'nowhere')), 'failed');
  const t0 = Date.now();
  assert.equal(await why(script('setInterval(() => {}, 1000)'), 300), 'timeout');
  assert.ok(Date.now() - t0 < 3000);
  assert.deepEqual(used(await readAgy({ tool: script(`console.log(${JSON.stringify(agy([bucket('gemini-weekly', 'weekly', 0.4)]))})`) })), [60]);
  assert.equal(await findTool('agy', [dir]), null);
  const mine = script('', 'agy');
  assert.equal(await findTool('agy', ['/nowhere', dir]), mine);
});

const limits = (primary, secondary = null) => ({ rateLimits: { limitId: 'codex', primary, secondary } });
test('Codex: windows are told apart by their length, seconds become milliseconds', () => {
  const r = parseCodexLimits(limits({ usedPercent: 20, windowDurationMins: 10080, resetsAt: NOW / 1000 }, { usedPercent: 100, windowDurationMins: 300, resetsAt: NOW / 1000 }));
  assert.deepEqual(r.windows.map((w) => [w.windowMs, w.used, w.resetsAt]), [[7 * DAY, 20, NOW], [5 * H, 100, NOW]]);
  assert.equal(parseCodexLimits(limits(null)).reason, 'empty');
  for (const x of [null, {}, { rateLimits: 3 }, limits({ used_percent: 20 }), limits({ usedPercent: '20', windowDurationMins: 300 }), limits({ usedPercent: 0, windowDurationMins: 0 })]) assert.equal(parseCodexLimits(x).reason, 'changed');
});
test('Codex: the talk, with a made-up app server', async () => {
  const server = (account, result) => script(`
    const say = (x) => console.log(JSON.stringify(x));
    let ready = false;
    require('readline').createInterface({ input: process.stdin }).on('line', (l) => {
      const m = JSON.parse(l);
      if (m.jsonrpc) process.exit(1);
      if (m.method === 'initialize') { console.log('a log line'); say({ id: m.id, result: { userAgent: 'x' } }); }
      if (m.method === 'initialized') { ready = true; say({ method: 'account/updated', params: {} }); }
      if (m.method === 'account/read' && ready) say(${JSON.stringify(account)});
      if (m.method === 'account/rateLimits/read') say(${JSON.stringify(result)});
    });`);
  const me = { id: 1, result: { account: { type: 'chatgpt', planType: 'plus' }, requiresOpenaiAuth: true } };
  const good = { id: 2, result: limits({ usedPercent: 38, windowDurationMins: 300, resetsAt: 1 }) };
  const ask = (a, b, ms = 5000) => readCodex({ tool: server(a, b), timeoutMs: ms });
  assert.deepEqual(used(await ask(me, good)), [38]);
  assert.equal((await ask({ id: 1, result: { account: null, requiresOpenaiAuth: true } }, good)).reason, 'signed-out');
  assert.equal((await ask({ id: 1, result: { account: { type: 'apiKey' } } }, good)).reason, 'api-key');
  assert.equal((await ask({ id: 1, result: {} }, good)).reason, 'changed');
  assert.equal((await ask(me, { id: 2, error: { code: -32601, message: 'Method not found' } })).reason, 'old-tool');
  assert.equal((await ask(me, { id: 2, error: { code: -32000, message: 'error sending request for url' } })).reason, 'offline');
  assert.equal((await ask(me, { id: 9 }, 300)).reason, 'timeout');
  assert.equal((await readCodex({ tool: script('process.exit(2)') })).reason, 'failed', 'gone before the first word');
  assert.equal(codexStep('null', () => {}), undefined);
});
test('the reason comes from a few words, and the text itself goes nowhere', () => {
  assert.equal(whyNot({ err: 'unknown command "usage"' }), 'old-tool');
  assert.equal(whyNot({ err: 'sign in', timedOut: true }), 'timeout');
  assert.deepEqual(Object.keys(parseAgy('x')), ['ok', 'reason']);
});

test('a tool is asked one question at a time and left alone while its answer is young', async () => {
  let clock = NOW;
  let calls = 0;
  let answer = { ok: true, windows: [{ windowMs: 5 * H, used: 10, resetsAt: NOW + H }] };
  let go;
  const file = path.join(dir, 'kept.json');
  const make = () => keeper(() => { calls += 1; return new Promise((r) => { go = () => r(answer); }); }, file, { clock: () => clock });
  const k = make();
  assert.equal(k.view().reading, true, 'nothing known yet is a wait, not a fault');
  await Promise.all([k.ask(), k.ask()]);
  await k.ask();
  assert.equal(calls, 1);
  assert.equal(k.view().reading, true);
  go(); await k.settled();
  assert.deepEqual([k.view().reading, k.view().windows[0].used], [false, 10]);
  await k.ask(); assert.equal(calls, 1);
  assert.deepEqual(Object.keys(JSON.parse(fs.readFileSync(file, 'utf8'))), ['at', 'body']);

  clock += FRESH_MS; answer = { ok: false, reason: 'offline' };
  await k.ask(); assert.equal(calls, 2); go(); await k.settled();
  assert.deepEqual([k.view().reason, k.view().windows[0].used], ['offline', 10], 'offline keeps the last number');
  await k.ask(); assert.equal(calls, 2, 'and does not ask again at once');

  const again = make();
  await again.ask();
  assert.equal(again.view().windows[0].used, 10, 'a restart starts from the last answer');
  go(); await again.settled();

  clock += FRESH_MS; answer = { ok: false, reason: 'signed-out' };
  await k.ask(); go(); await k.settled();
  assert.deepEqual([k.view().reason, k.view().windows], ['signed-out', null], 'the number of an account that left goes too');
});

const win = (u, windowMs, inMs) => ({ used: u, windowMs, resetsAt: NOW + inMs });
const textOf = rawText;
const none = { at: null, windows: null, reason: 'not-installed', reading: false };
const list = (o) => providersOf({ state: null, gemini: none, codex: none, now: NOW, ...o });
test('a provider has the windows of the quota card: used, elapsed, forecast, the short one first', () => {
  const [g, c] = list({ gemini: { at: NOW, windows: [win(23, 7 * DAY, 2 * DAY), win(0, 5 * H, 4 * H)], reason: null, reading: false } });
  assert.deepEqual(g.windows.map((w) => [w.used, w.windowMs, w.resetsInMs, w.expired]), [[0, 5 * H, 4 * H, false], [23, 7 * DAY, 2 * DAY, false]]);
  assert.equal(g.windows[1].forecast.known, true);
  assert.deepEqual([g.stale, g.reason, c.windows.length, c.reason], [false, null, 0, 'not-installed']);
});
test('an old number keeps its place and is marked old; without a number there is a wait or a reason', () => {
  const old = list({ gemini: { at: NOW - 3 * H, windows: [win(20, 7 * DAY, DAY)], reason: 'offline', reading: true } })[0];
  assert.deepEqual([old.windows.length, old.stale, old.reading, old.reason], [1, true, false, null]);
  assert.equal(list({ gemini: { at: null, windows: null, reason: null, reading: true } })[0].reading, true);
});
test('Gemini is not shown twice: the group of the Antigravity app has it already', () => {
  const cli = { at: NOW, windows: [win(50, 7 * DAY, DAY)], reason: null, reading: false };
  const names = (agQuota) => list({ state: { agQuota }, gemini: cli }).map((p) => p.name);
  assert.deepEqual(names({ ok: true, groups: [{ key: 'gemini', buckets: [] }] }), ['Codex']);
  assert.deepEqual(names({ ok: true, groups: [{ key: '3p', buckets: [] }] }), ['Gemini', 'Codex']);
  assert.deepEqual(names({ ok: false, reason: 'idle' }), ['Gemini', 'Codex']);
});
test('the card: Claude alone keeps its layout, others get the same rows, a missing one takes one quiet line', () => {
  const page = (quotas) => textOf(devtoolsView({ generatedAt: NOW, projects: [], unassignedSessions: [], waiting: [], usage: { ok: false }, decisions: [], tasks: [], worktrees: [], ghosts: [], repos: [], alerts: [], surfaces: [], quota: { ok: true, at: NOW, fiveHour: list({ codex: { at: NOW, windows: [win(30, 5 * H, H)] } })[1].windows[0], scoped: [] } }, { ui: { quotas } }));
  const alone = page(list({}));
  assert.doesNotMatch(alone, /dt-quota many/);
  assert.equal(alone.match(/class="dt-ai-none"/g).length, 1);
  assert.doesNotMatch(page(null), /dt-ai-none/);
  const src = { at: NOW, windows: [win(23, 7 * DAY, 2 * DAY)], reason: null, reading: false };
  const all = page(list({ gemini: src, codex: src }));
  assert.match(all, /dt-quota many/);
  assert.match(all, /data-qk="ai-gemini-10080"/);
  assert.match(all, /data-qk="ai-codex-10080"/);
  assert.doesNotMatch(all, /dt-ai-none/);
});
test('every reason has its words in both languages, and every AI its picture', () => {
  for (const lang of ['vi', 'en']) for (const reason of ['not-installed', 'signed-out', 'offline', 'timeout', 'changed', 'old-tool', 'api-key', 'empty', 'failed'])
    assert.doesNotMatch(tIn(lang, `dt.aiWhy.${reason}`), /aiWhy/, reason);
  const pics = ['Claude', 'Gemini', 'Codex', 'Cursor', 'Antigravity'].map((n) => textOf(providerPic(n)));
  assert.equal(new Set(pics).size, 5);
  globalThis.APP_ICONS = { Claude: 'data:image/png;base64,AAAA', Codex: 'https://example.com/x.png' };
  assert.match(textOf(providerPic('Claude')), /<img/);
  assert.match(textOf(providerPic('Codex')), /<svg/, 'only a picture handed over by the app, never one from the web');
  delete globalThis.APP_ICONS;
});
