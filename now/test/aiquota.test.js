import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import vm from 'node:vm';
import { parseAgy, readAgy } from '../src/collect/agycli.js';
import { codexStep, parseCodexLimits, readCodex } from '../src/collect/codex.js';
import { FRESH_MS, keeper, leftOf, levelOf, rowsOf } from '../src/collect/aiquota.js';
import { forecastOf } from '../src/collect/quota.js';
import { findTool, whyNot } from '../src/lib/tool.js';

/* One row per AI (src/collect/aiquota.js). Every answer here is made up; the tools are little scripts written on the spot. */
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
const none = { windows: null, reason: 'not-installed', reading: false };
const rows = (o) => rowsOf({ state: null, gemini: none, codex: none, now: NOW, ...o });
test('a row leads with the tighter window and says when it refreshes', () => {
  const [claude, gemini, codex] = rows({ state: { quota: { ok: true, at: NOW, fiveHour: win(38, 5 * H, 3 * H), sevenDay: win(86, 7 * DAY, 10 * H) } }, codex: { at: NOW, windows: [win(0, 5 * H, 5 * H)], reason: null } });
  assert.deepEqual(claude.windows.map((w) => [w.name, w.left, w.used, w.again]), [['Tuần', 14, 86, 'làm mới sau 10 giờ'], ['5 giờ', 62, 38, 'làm mới sau 3 giờ']]);
  assert.deepEqual(claude.windows.map((w) => [w.parts, w.in]), [[7, '10 giờ'], [5, claude.windows[1].in]], 'the bar has a part a day, or an hour');
  assert.ok(claude.windows.every((w) => w.time >= 0 && w.time <= 100));
  assert.deepEqual([gemini.state, gemini.why], ['none', 'Chưa có Antigravity trên máy này']);
  assert.deepEqual([codex.windows[0].left, codex.why, codex.old], [100, null, null]);
  assert.equal(rows({ lang: 'en' })[2].why, 'Codex is not on this Mac');
});
test('before the first reading a row waits; an old number says its age and why; a window past its refresh is dropped', () => {
  assert.deepEqual(rows({ gemini: { windows: null, reason: null, reading: true } }).map((r) => r.state), ['loading', 'loading', 'none']);
  const g = rows({ gemini: { at: NOW - 3 * H, windows: [win(20, 7 * DAY, DAY), win(90, 5 * H, -1)], reason: 'offline', reading: false } })[1];
  assert.deepEqual([g.windows.length, g.windows[0].left, g.old, g.why], [1, 80, 'Số từ 3 giờ trước', 'Không có mạng nên chưa đọc được']);
  const gone = rows({ gemini: { at: NOW - 3 * H, windows: [win(90, 5 * H, -1)], reason: null, reading: false } })[1];
  assert.deepEqual([gone.state, gone.reason], ['none', 'rolled']);
});
test('Claude: each way of failing has its words, and one of its own words is never missing', () => {
  const why = (quota) => rows({ state: { quota } })[0].reason;
  assert.deepEqual(['no-auth', 'token-expired', 'network', 'http', 'broken'].map((reason) => why({ ok: false, reason })), ['signed-out', 'expired', 'offline', 'refused', 'changed']);
  assert.equal(rows({ state: { quota: { ok: false, reason: 'idle' } } })[0].state, 'loading');
  for (const lang of ['vi', 'en']) for (const reason of ['not-installed', 'signed-out', 'expired', 'offline', 'timeout', 'refused', 'changed', 'old-tool', 'api-key', 'open-app', 'locked', 'empty', 'failed'])
    assert.doesNotMatch(rows({ lang, codex: { windows: null, reason, reading: false } })[2].why, /aq\.why/, reason);
});
test('Gemini: the Antigravity app or its command line tool, whichever is newer', () => {
  const app = (at, stale, more = {}) => ({ agQuota: { ok: true, at, stale, groups: [{ key: 'gemini', buckets: [win(30, 7 * DAY, DAY)] }, { key: '3p', buckets: [win(99, 7 * DAY, DAY)] }], ...more } });
  const cli = { at: NOW, windows: [win(50, 7 * DAY, DAY)], reason: null, reading: false };
  const left = (state, gemini) => rows({ state, gemini })[1].windows.map((w) => w.left);
  assert.deepEqual(left(app(NOW, false), none), [70]);
  assert.deepEqual(left(app(NOW - H, true), cli), [50]);
  const closed = rows({ state: app(NOW - H, true, { degraded: 'not-running' }) })[1];
  assert.deepEqual([closed.windows[0].left, closed.why], [70, 'Mở Antigravity để đọc số mới']);
  assert.equal(rows({ state: { agQuota: { ok: false, reason: 'not-running' } } })[1].reason, 'open-app');
});
test('whole percents: only nothing is 0 and only everything is 100', () => {
  assert.deepEqual([0, 0.3, 23.4, 99.7, 100].map(leftOf), [100, 99, 77, 1, 0]);
});
test('a week is judged by pace, with the rule of the page and the menu bar', () => {
  const page = fs.readFileSync(new URL('../../devtools/index.html', import.meta.url), 'utf8');
  const quotaLv = vm.runInNewContext(`${page.slice(page.indexOf('function quotaLv('), page.indexOf('/* AI: both tabs'))}; quotaLv`);
  for (let u = 0; u <= 100; u += 4) for (let gone = 0; gone < 7; gone += 0.25) {
    const forecast = forecastOf(u, NOW + (7 - gone) * DAY, 7 * DAY, NOW);
    const theirs = quotaLv({ used: u, known: forecast.known, exhaustInMs: forecast.willExhaust ? forecast.exhaustInMs : null, elapsed: gone / 7 });
    assert.equal(levelOf({ used: u, windowMs: 7 * DAY, forecast }), theirs, `${u}% after ${gone} days`);
  }
  assert.deepEqual([79, 80, 100].map((u) => levelOf({ used: u, windowMs: 5 * H, forecast: forecastOf(u, NOW + H, 5 * H, NOW) })), ['ok', 'warn', 'bad']);
});
