import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { createHandler } from '../src/ai/proxy.js';
import { loadCatalog, updateNode } from '../src/ai/catalog.js';
import { reqUrl } from '../src/reqpath.js';
import { start } from '../mcp/server.js';

/**
 * Cổng này chỉ dành cho chính máy này: trang web ở nơi khác không được gọi vào, dù là cổng AI,
 * dashboard hay MCP. Bản Rust (server/src/guard.rs) có cùng luật và cùng bộ ca thử.
 */

const ROOT = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');

function listen(fn) {
  const server = http.createServer(fn);
  return new Promise((resolve) => server.listen(0, '127.0.0.1', () => resolve(server)));
}

async function freePort() {
  const s = await listen(() => {});
  const { port } = s.address();
  await new Promise((r) => s.close(r));
  return port;
}

/** `fetch` không cho đặt Host hay Origin, nên gọi thẳng `http.request`. */
function ask(port, method, target, headers = {}, body) {
  return new Promise((resolve, reject) => {
    const req = http.request({ host: '127.0.0.1', port, method, path: target, headers }, (res) => {
      let text = '';
      res.on('data', (c) => { text += c; });
      res.on('end', () => resolve({ status: res.statusCode, text }));
    });
    req.on('error', reject);
    req.end(body);
  });
}

const refused = (port) => [
  { origin: 'https://elsewhere.example' },
  { origin: 'null' },
  { origin: '' },
  { origin: `https://localhost:${port}` },
  { origin: `http://localhost:${port + 1}` },
  { origin: `http://localhost:${port}.elsewhere.example` },
  { host: `elsewhere.example:${port}` },
  { host: 'elsewhere.example' },
  { host: 'localhost' },
  { host: `localhost:${port + 1}` },
  { host: `elsewhere.example:${port}`, origin: `http://elsewhere.example:${port}` },
];

// Qua tunnel: `Host` đã đổi thành đúng cổng này, chỉ còn header tunnel tự thêm.
const PROXY = ['cf-connecting-ip', 'Cf-Ray', 'cdn-loop', 'X-Forwarded-For', 'x-forwarded-host', 'x-forwarded-proto', 'forwarded', 'via', 'x-real-ip'];

const welcome = (port) => [
  {},
  { 'user-agent': 'OpenAI/JS 4', 'x-stainless-lang': 'js', 'anthropic-version': '2023-06-01', 'x-api-key': 'fake' },
  { host: `localhost:${port}` },
  { host: `LOCALHOST:${port}` },
  { host: `[::1]:${port}` },
  { origin: `http://localhost:${port}` },
  { origin: `http://127.0.0.1:${port}` },
  { origin: `http://[::1]:${port}` },
];

test('server.js: trang ở nơi khác bị từ chối ở mọi đường, người gọi trên máy vẫn vào được', async () => {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), 'now-origin-'));
  const port = await freePort();
  const child = spawn(process.execPath, ['server.js'], {
    cwd: ROOT,
    env: { PATH: process.env.PATH, HOME: home, NOW_PORT: String(port), NOW_ROOTS: home, NOW_DATA_DIR: path.join(home, 'data') },
    stdio: 'ignore',
  });
  try {
    for (let i = 0; ; i += 1) {
      try { await ask(port, 'GET', '/api/ping'); break; } catch (err) {
        if (i > 100) throw err;
        await new Promise((r) => setTimeout(r, 50));
      }
    }
    for (const headers of refused(port)) {
      for (const [method, target] of [['GET', '/'], ['GET', '/api/ping'], ['GET', '/v1/models'], ['GET', '/api/ai'], ['POST', '/api/ai/nodes/groq'], ['POST', '/mcp'], ['OPTIONS', '/api/ai/keys']]) {
        const r = await ask(port, method, target, headers);
        assert.equal(r.status, 403, `${method} ${target} ${JSON.stringify(headers)}`);
      }
    }
    // Kèm khóa MCP đúng hay không cũng vậy.
    const support = path.join(home, 'Library', 'Application Support', 'Dev Tools');
    fs.mkdirSync(support, { recursive: true });
    fs.writeFileSync(path.join(support, 'agent.key'), 'k'.repeat(64));
    const routes = [
      ['GET', '/'], ['GET', '/styles.css'], ['GET', '/api/ping'], ['GET', '/api/state'], ['GET', '/api/stream'], ['GET', '/v1/models'], ['GET', '/api/ai'],
      ['POST', '/v1/chat/completions'], ['POST', '/v1/messages'], ['POST', '/v1/embeddings'], ['POST', '/v1/audio/speech'],
      ['POST', '/api/ai/keys'], ['POST', '/api/ai/nodes/groq'], ['POST', '/api/open'], ['POST', '/mcp'], ['OPTIONS', '/api/ai/keys'],
    ];
    for (const name of PROXY) {
      for (const key of [{}, { authorization: `Bearer ${'k'.repeat(64)}` }]) {
        for (const [method, target] of routes) {
          const r = await ask(port, method, target, { [name]: 'x', ...key });
          assert.equal(r.status, 403, `${method} ${target} ${name}`);
        }
      }
    }
    for (const headers of welcome(port)) {
      for (const target of ['/', '/api/ping', '/v1/models', '/api/ai']) {
        const r = await ask(port, 'GET', target, headers);
        assert.equal(r.status, 200, `${target} ${JSON.stringify(headers)}`);
      }
    }
    // Đường ghi của chính dashboard: 400 vì thân rỗng, tức là đã qua được cửa.
    const own = await ask(port, 'POST', '/api/open', { origin: `http://localhost:${port}` }, 'x');
    assert.equal(own.status, 400);
    assert.equal(fs.existsSync(path.join(home, '.now-dashboard', 'ai.json')), false, 'yêu cầu bị từ chối mà vẫn ghi cấu hình');
  } finally {
    const gone = new Promise((r) => child.once('exit', r));
    child.kill('SIGKILL');
    await gone;
    fs.rmSync(home, { recursive: true, force: true });
  }
});

test('MCP chạy riêng cũng có cùng cửa', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'now-origin-mcp-'));
  const mcp = await start({ port: 0, settingsFile: path.join(dir, 's.json'), aiFile: path.join(dir, 'ai.json') });
  try {
    const body = JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'tools/list' });
    const base = { 'content-type': 'application/json', accept: 'application/json, text/event-stream' };
    for (const h of refused(mcp.port)) assert.equal((await ask(mcp.port, 'POST', '/mcp', { ...base, ...h }, body)).status, 403, JSON.stringify(h));
    for (const name of PROXY) assert.equal((await ask(mcp.port, 'POST', '/mcp', { ...base, [name]: 'x' }, body)).status, 403, name);
    for (const h of welcome(mcp.port)) assert.equal((await ask(mcp.port, 'POST', '/mcp', { ...base, ...h }, body)).status, 200, JSON.stringify(h));
  } finally {
    await mcp.close();
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('đổi địa chỉ nguồn thì khóa trong bộ nhớ bị quên, sửa thứ khác thì giữ', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'now-origin-key-'));
  const file = path.join(dir, 'ai.json');
  const handle = createHandler({ file, load: () => loadCatalog(file), env: {}, memory: new Map() });
  const seen = [];
  const other = await listen((req, res) => { seen.push(req.headers.authorization ?? null); res.end('{"data":[]}'); });
  const gw = await listen((req, res) => { handle(req, res, reqUrl(req.url)); });
  const port = gw.address().port;
  const send = async (target, body) => {
    const r = await ask(port, 'POST', target, { 'content-type': 'application/json' }, JSON.stringify(body));
    assert.equal(r.status, 200, r.text);
  };
  const from = async () => JSON.parse((await ask(port, 'GET', '/api/ai')).text).providers.find((p) => p.id === 'groq').keyFrom;
  const elsewhere = `http://127.0.0.1:${other.address().port}/v1`;
  try {
    await send('/api/ai/keys', { provider: 'groq', apiKey: 'fake-key' });
    await send('/api/ai/nodes/groq', { vault: 'GROQ_API_KEY' });
    await send('/api/ai/nodes/groq', { baseUrl: 'https://api.groq.com/openai/v1/' });
    assert.equal(await from(), 'memory', 'địa chỉ không đổi thì giữ khóa');

    await send('/api/ai/nodes/groq', { baseUrl: elsewhere });
    await send('/api/ai/nodes/groq', { baseUrl: 'https://api.groq.com/openai/v1' });
    assert.equal(await from(), null, 'đổi đi rồi đổi về vẫn phải quên');

    // MCP và người dùng sửa thẳng ai.json, không qua đường của cổng AI.
    await send('/api/ai/keys', { provider: 'groq', apiKey: 'fake-key' });
    updateNode(file, 'groq', { baseUrl: elsewhere });
    await ask(port, 'GET', '/api/ai/live');
    assert.deepEqual(seen, [], 'khóa cũ không được tới địa chỉ mới');
    assert.equal(await from(), null);

    await send('/api/ai/keys', { provider: 'groq', apiKey: 'new-fake' });
    assert.equal(await from(), 'memory', 'nhập lại khóa cho địa chỉ mới thì dùng được');
  } finally {
    for (const s of [gw, other]) { s.closeAllConnections?.(); s.close(); }
    fs.rmSync(dir, { recursive: true, force: true });
  }
});
