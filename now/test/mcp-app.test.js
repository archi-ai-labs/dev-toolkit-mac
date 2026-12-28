import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import http from 'node:http';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';

// The agent tools on /mcp: who may see them, what reaches the app, and what happens when it is not running.
// A pretend app answers on a socket in a temporary folder.

const { start } = await import('../mcp/server.js');
const { access, callApp } = await import('../mcp/app-bridge.js');
const { summary } = await import('../mcp/app-usage.js');

const KEY = 'k'.repeat(64);
const CONFIG = ['config_keys', 'config_read', 'config_rename', 'config_set', 'config_set_type'];

function folder() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mcp-app-'));
  fs.writeFileSync(path.join(dir, 'agent.key'), KEY, { mode: 0o600 });
  return dir;
}

function pretendApp(dir, answer) {
  const seen = [];
  const server = net.createServer((socket) => {
    let text = '';
    socket.on('data', (chunk) => {
      text += chunk;
      if (!text.includes('\n')) return;
      const request = JSON.parse(text);
      seen.push(request);
      socket.end(`${JSON.stringify(answer(request))}\n`);
    });
  });
  return new Promise((resolve) => server.listen(path.join(dir, 'agent.sock'), () => resolve({ seen, close: () => server.close() })));
}

// The server keeps no session, so one JSON-RPC request per call is all a client needs.
function client(port, headers) {
  const rpc = async (method, params) => {
    const res = await fetch(`http://127.0.0.1:${port}/mcp`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', accept: 'application/json, text/event-stream', ...headers },
      body: JSON.stringify({ jsonrpc: '2.0', id: 1, method, params }),
    });
    return (await res.json());
  };
  return {
    listTools: async () => (await rpc('tools/list')).result,
    callTool: async (params) => {
      const answer = await rpc('tools/call', params);
      return answer.result ?? { isError: true, content: [{ type: 'text', text: answer.error.message }] };
    },
    close: async () => {},
  };
}

const names = async (c) => (await c.listTools()).tools.map((t) => t.name).sort();
const text = (r) => r.content[0].text;
const bearer = { authorization: `Bearer ${KEY}`, 'x-agent-name': 'tester' };

test('app tools are only for a caller on this Mac with the key', async () => {
  const dir = folder();
  const app = await pretendApp(dir, () => ({ ok: true, result: { goals: [] } }));
  const server = await start({ appDir: dir });
  try {
    for (const headers of [{}, { authorization: 'Bearer wrong' }, { authorization: `Bearer ${'x'.repeat(64)}` }]) {
      const c = await client(server.port, headers);
      assert.deepEqual(await names(c), CONFIG);
      const r = await c.callTool({ name: 'habits', arguments: {} });
      assert.equal(r.isError, true);
      await c.close();
    }
    assert.equal(app.seen.length, 0, 'nothing reached the app');

    const c = await client(server.port, bearer);
    assert.ok((await names(c)).includes('habit_change'));
    assert.equal(text(await c.callTool({ name: 'habits', arguments: {} })), '{"goals":[]}');
    assert.deepEqual(app.seen.at(-1), { action: 'habits.read', args: {}, client: 'tester' });
    // Arguments the tool does not have never leave NOW.
    const bad = await c.callTool({ name: 'habits', arguments: { command: 'ls' } });
    assert.equal(bad.isError, true);
    assert.equal(app.seen.length, 1);
    await c.close();
  } finally {
    await server.close();
    app.close();
  }
});

// Through a tunnel, cloudflared rewrites Host to localhost, so only the headers it adds give it away.
test('a request through a proxy or tunnel gets no tool at all, with or without the key', async () => {
  const dir = folder();
  const settingsFile = path.join(dir, 'settings.json');
  const aiFile = path.join(dir, 'ai.json');
  const app = await pretendApp(dir, () => ({ ok: true, result: {} }));
  const server = await start({ appDir: dir, settingsFile, aiFile });
  const send = (extra, method, params) => fetch(`http://127.0.0.1:${server.port}/mcp`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', accept: 'application/json, text/event-stream', ...extra },
    body: JSON.stringify({ jsonrpc: '2.0', id: 1, method, params }),
  });
  const calls = [
    ['tools/list'],
    ['tools/call', { name: 'config_read', arguments: {} }],
    ['tools/call', { name: 'config_set', arguments: { path: ['language'], value: 'en' } }],
    ['tools/call', { name: 'habits', arguments: {} }],
  ];
  try {
    for (const extra of ['cf-connecting-ip', 'cf-ray', 'cdn-loop', 'x-forwarded-for', 'x-forwarded-host', 'x-forwarded-proto', 'forwarded', 'via', 'x-real-ip'].map((name) => ({ [name]: 'x' }))) {
      for (const headers of [extra, { ...bearer, ...extra }]) {
        for (const [method, params] of calls) {
          const res = await send(headers, method, params);
          assert.equal(res.status, 403, `${method} ${JSON.stringify(extra)}`);
          assert.equal((await res.json()).result, undefined);
        }
      }
    }
    assert.equal(app.seen.length, 0, 'nothing reached the app');
    assert.equal(fs.existsSync(settingsFile), false, 'nothing was written');

    // The same calls straight from this Mac still work, key or not.
    assert.deepEqual(await names(client(server.port, {})), CONFIG);
    assert.equal((await client(server.port, {}).callTool({ name: 'config_set', arguments: { path: ['language'], value: 'en' } })).isError, undefined);
    assert.equal(fs.existsSync(settingsFile), true);
  } finally {
    await server.close();
    app.close();
  }
});

test('a web page is refused before any tool', async () => {
  const dir = folder();
  const server = await start({ appDir: dir });
  const status = (headers) => new Promise((resolve) => {
    const req = http.request({ host: '127.0.0.1', port: server.port, path: '/mcp', method: 'POST', headers }, (res) => { res.resume(); resolve(res.statusCode); });
    req.end('{}');
  });
  try {
    assert.equal(await status({ ...bearer, origin: 'https://elsewhere.example' }), 403);
    assert.equal(await status({ ...bearer, host: `elsewhere.example:${server.port}` }), 403);
  } finally {
    await server.close();
  }
});

test('the app not running is a short, clear error', async () => {
  const dir = folder();
  const r = await callApp('habits.read', {}, { dir });
  assert.equal(r.ok, false);
  assert.match(r.error, /not running/);
  assert.deepEqual(fs.readdirSync(dir), ['agent.key'], 'NOW writes no file of the app');
});

test('a refusal comes back with the item as it is now', async () => {
  const dir = folder();
  const app = await pretendApp(dir, () => ({ ok: false, error: 'It changed since you read it.', current: { habit: { v: 'ab' } } }));
  const server = await start({ appDir: dir });
  try {
    const c = await client(server.port, bearer);
    const r = await c.callTool({ name: 'habit_change', arguments: { op: 'edit', id: 'h', v: 'cd' } });
    assert.equal(r.isError, true);
    assert.equal(text(r), 'It changed since you read it. {"habit":{"v":"ab"}}');
    await c.close();
  } finally {
    await server.close();
    app.close();
  }
});

test('without a key file there is no access', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mcp-nokey-'));
  assert.equal(access({ headers: { authorization: `Bearer ${KEY}` } }, dir), 'nokey');
});

test('health and ports go to the app, usage is NOW own and carries no projects', async () => {
  const dir = folder();
  const app = await pretendApp(dir, () => ({ ok: true, result: { ports: [] } }));
  const server = await start({ appDir: dir });
  try {
    const c = await client(server.port, bearer);
    await c.callTool({ name: 'mac_status', arguments: { what: 'ports', detail: true } });
    await c.callTool({ name: 'mac_status', arguments: { what: 'health', detail: true } });
    assert.deepEqual(app.seen.map((r) => [r.action, r.args]), [['mac.ports', { detail: true }], ['mac.health', { detail: true }]]);
    assert.equal((await c.callTool({ name: 'mac_status', arguments: { what: 'kill' } })).isError, true);
    assert.equal(app.seen.length, 2);
  } finally {
    await server.close();
    app.close();
  }
  const day = { msgs: 3, inTok: 10, out: 20, cw5: 1, cw1: 2, cr: 100, cost: 0.123 };
  const usage = { ok: true, today: day, d7: day, d30: day, models: [{ key: 'claude-x', out: 20, cost: 0.1 }], projects: [{ key: '/Users/someone/secret-client' }] };
  const out = summary(usage, { ok: false }, true);
  assert.equal(out.today.cacheWrite, 3);
  assert.equal(out.today.usd, 0.12);
  assert.equal(out.models[0].model, 'claude-x');
  assert.ok(!JSON.stringify(out).includes('secret-client'));
});
