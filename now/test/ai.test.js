import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { toAnthropicBody } from '../src/ai/anthropic.js';
import { findModel, loadCatalog, mergeCatalog, omlxBase } from '../src/ai/catalog.js';
import { createHandler, handleAi, isAiPath } from '../src/ai/proxy.js';
import { reqUrl } from '../src/reqpath.js';
import { pullSse } from '../src/ai/sse.js';

/**
 * Cổng AI: hai kiểu nguồn (key / local), tag capabilities gắn trước, và một request
 * hỏng không được gọi upstream khi chưa đủ khóa hoặc model.
 * Phần HTTP dùng upstream giả trên 127.0.0.1 — không đụng OpenRouter hay Claude thật.
 */

// Không đọc cài đặt oMLX thật của máy đang chạy test.
process.env.OMLX_SETTINGS = path.join(os.tmpdir(), 'no-such-omlx', 'settings.json');

function listen(fn) {
  const server = http.createServer(fn);
  return new Promise((resolve) => server.listen(0, '127.0.0.1', () => resolve(server)));
}

function origin(server) {
  return `http://127.0.0.1:${server.address().port}`;
}

function stop(server) {
  server.closeAllConnections?.();
  return new Promise((resolve) => server.close(() => resolve()));
}

async function sink(req) {
  for await (const _chunk of req) { /* bỏ body */ }
}

async function gateway(handle) {
  return listen((req, res) => {
    handle(req, res, reqUrl(req.url)).catch((err) => {
      if (!res.headersSent) {
        res.writeHead(500, { 'content-type': 'text/plain; charset=utf-8' });
        res.end(err.stack || String(err));
      } else if (!res.writableEnded) res.end();
    });
  });
}

async function call(server, method, pathname, body) {
  const res = await fetch(origin(server) + pathname, {
    method,
    headers: body === undefined ? {} : { 'content-type': 'application/json' },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await res.text();
  let json = null;
  try { json = JSON.parse(text); } catch { /* chữ thường */ }
  return { status: res.status, json, text };
}

function pointed(base) {
  return mergeCatalog({
    providers: [
      { id: 'openrouter', baseUrl: `${base}/v1` },
      { id: 'claude', baseUrl: base },
      { id: 'local', baseUrl: `${base}/v1` },
    ],
  });
}

test('đường dashboard không thuộc cổng AI và không bị ghi đè', async () => {
  assert.equal(isAiPath('/api/state'), false);
  assert.equal(isAiPath('/api/ping'), false);
  assert.equal(isAiPath('/api/badge'), false);
  assert.equal(isAiPath('/'), false);
  assert.equal(isAiPath('/v1/models'), true);
  assert.equal(isAiPath('/api/ai'), true);
  assert.equal(isAiPath('/api/ai/keys'), true);
  let writes = 0;
  const res = {
    writeHead() { writes += 1; },
    end() { writes += 1; },
    headersSent: false,
    writableEnded: false,
  };
  const handled = await handleAi({ method: 'GET', url: '/api/state' }, res, reqUrl('/api/state'));
  assert.equal(handled, false);
  assert.equal(writes, 0);
});

test('server.js hỏi cổng AI trước file tĩnh', () => {
  const src = fs.readFileSync(new URL('../server.js', import.meta.url), 'utf8');
  const ai = src.indexOf('await handleAi');
  const stat = src.indexOf('return serveStatic');
  assert.ok(ai > 0 && stat > ai);
});

test('catalog: nguồn có sẵn, ghi đè địa chỉ, thêm cổng, bỏ mục hỏng', () => {
  const fresh = mergeCatalog(null);
  assert.deepEqual(fresh.providers.map((p) => p.id), ['openrouter', 'groq', 'claude', 'local', 'omlx']);
  assert.equal(fresh.providers[0].mode, 'key');
  assert.equal(fresh.providers.find((p) => p.id === 'local').mode, 'local');
  const groq = fresh.providers.find((p) => p.id === 'groq');
  assert.equal(groq.mode, 'key');
  assert.equal(groq.baseUrl, 'https://api.groq.com/openai/v1');
  assert.equal(groq.apiKeyEnv, 'GROQ_API_KEY');
  assert.deepEqual(groq.models.map((m) => m.id), ['openai/gpt-oss-120b', 'openai/gpt-oss-20b', 'qwen/qwen3.8-27b']);
  assert.equal(findModel(fresh, 'openai/gpt-oss-120b').provider.id, 'groq');
  assert.equal(findModel(fresh, 'qwen/qwen3.8-27b').upstream, 'qwen/qwen3.8-27b');
  assert.equal(findModel(fresh, 'openrouter/free').provider.id, 'openrouter');
  assert.deepEqual(fresh.providers[0].models[0].capabilities, ['language']);
  fresh.providers[0].models.push({ id: 'x', upstream: 'x', capabilities: ['language'] });
  assert.equal(mergeCatalog(null).providers[0].models.length, 1);

  const mixed = mergeCatalog({
    providers: [
      { id: 'openrouter', mode: 'local', baseUrl: 'http://127.0.0.1:9/v1', models: [
        { id: 'openrouter/free', upstream: 'openrouter/free', capabilities: ['language'] },
        { id: 'pen', upstream: 'pen-image', capabilities: ['image'] },
      ] },
      { id: 'box', mode: 'local', adapter: 'openai', baseUrl: 'http://127.0.0.1:8188/v1', models: [
        { id: 'box-clip', upstream: 'clip', capabilities: ['video'] },
      ] },
      { id: 'Bad', mode: 'key', adapter: 'openai', baseUrl: 'http://127.0.0.1:1', apiKeyEnv: 'X', models: [] },
      { id: 'nope', mode: 'cloud', adapter: 'openai', baseUrl: 'http://127.0.0.1:1', models: [] },
    ],
  });
  const openrouter = mixed.providers.find((p) => p.id === 'openrouter');
  assert.equal(openrouter.mode, 'local');
  assert.equal(openrouter.apiKeyEnv, undefined);
  assert.equal(openrouter.baseUrl, 'http://127.0.0.1:9/v1');
  assert.ok(openrouter.models.some((m) => m.id === 'pen' && m.capabilities.includes('image')));
  assert.deepEqual(openrouter.models.map((m) => m.id), ['openrouter/free', 'pen']);
  assert.ok(mixed.providers.some((p) => p.id === 'box' && p.mode === 'local'));
  assert.equal(mixed.ignored.some((i) => i.id === 'openrouter'), false);
  assert.ok(mixed.ignored.some((i) => i.id === 'Bad'));
  assert.equal(mixed.providers.some((p) => p.id === 'nope'), false);

  const hit = findModel(mixed, 'openrouter/free');
  assert.equal(hit.provider.id, 'openrouter');
  assert.equal(hit.upstream, 'openrouter/free');
  const renamed = mergeCatalog({
    providers: [{
      id: 'groq',
      apiKeyEnv: 'GROQ_KEY',
      models: [{ id: 'openai/gpt-oss-20b', upstream: 'openai/gpt-oss-20b', capabilities: ['language'] }],
    }],
  });
  const groqNext = renamed.providers.find((p) => p.id === 'groq');
  assert.equal(groqNext.apiKeyEnv, 'GROQ_KEY');
  assert.deepEqual(groqNext.models.map((m) => m.id), ['openai/gpt-oss-20b']);
  assert.equal(findModel(renamed, 'openai/gpt-oss-120b'), null);
  assert.equal(findModel(mergeCatalog(null), 'local/llama3.2').upstream, 'llama3.2');
  assert.equal(findModel(mergeCatalog(null), 'missing'), null);

  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ai-catalog-'));
  const broken = path.join(dir, 'broken.json');
  fs.writeFileSync(broken, '{');
  const loaded = loadCatalog(broken);
  assert.equal(loaded.providers.length, 5);
  assert.ok(loaded.ignored.length >= 1);
  assert.equal(loadCatalog(path.join(dir, 'absent.json')).providers.length, 5);
});

test('oMLX: cổng lấy từ cài đặt của nó, hỏng hay thiếu thì về mặc định, ai.json luôn thắng', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'omlx-'));
  const file = path.join(dir, 'settings.json');
  const put = (v) => fs.writeFileSync(file, typeof v === 'string' ? v : JSON.stringify(v));
  put({ server: { port: 8123, host: '192.0.2.1' }, auth: { api_key: 'secret' } });
  assert.equal(omlxBase(file), 'http://127.0.0.1:8123/v1');
  for (const bad of ['{', 'null', {}, { server: null }, { server: { port: '8123' } }, { server: { port: 0 } }, { server: { port: 70000 } }]) {
    put(bad);
    assert.equal(omlxBase(file), null);
  }
  assert.equal(omlxBase(path.join(dir, 'absent.json')), null);
  const at = (cat) => cat.providers.find((p) => p.id === 'omlx').baseUrl;
  assert.equal(at(mergeCatalog(null)), 'http://127.0.0.1:8000/v1');
  assert.equal(at(mergeCatalog(null, 'http://127.0.0.1:8123/v1')), 'http://127.0.0.1:8123/v1');
  assert.equal(at(mergeCatalog({ providers: [{ id: 'omlx', baseUrl: 'http://127.0.0.1:9/v1' }] }, 'http://127.0.0.1:8123/v1')), 'http://127.0.0.1:9/v1');
  assert.equal(at(mergeCatalog(null)), 'http://127.0.0.1:8000/v1');
});

test('Ollama và oMLX cạnh nhau: cùng tên model vẫn đi đúng nơi, một bên tắt không ảnh hưởng bên kia', async () => {
  const seen = [];
  const box = (name) => listen(async (req, res) => {
    let body = '';
    for await (const c of req) body += c;
    seen.push({ name, model: JSON.parse(body).model, auth: req.headers.authorization || null });
    res.writeHead(200, { 'content-type': 'application/json' });
    res.end(JSON.stringify({ choices: [{ message: { content: name } }] }));
  });
  const ollama = await box('ollama');
  const omlx = await box('omlx');
  const catalog = mergeCatalog({ providers: [
    { id: 'local', baseUrl: `${origin(ollama)}/v1` },
    { id: 'omlx', baseUrl: `${origin(omlx)}/v1` },
  ] });
  const gw = await gateway(createHandler({ load: () => catalog, memory: new Map(), env: {} }));
  const ask = (model) => call(gw, 'POST', '/v1/chat/completions', { model, messages: [{ role: 'user', content: 'hi' }] });
  try {
    assert.equal((await ask('local/same')).json.choices[0].message.content, 'ollama');
    assert.equal((await ask('omlx/same')).json.choices[0].message.content, 'omlx');
    assert.deepEqual(seen, [{ name: 'ollama', model: 'same', auth: null }, { name: 'omlx', model: 'same', auth: null }]);
    await stop(ollama);
    assert.ok((await ask('local/same')).status >= 500);
    assert.equal((await ask('omlx/same')).status, 200);
  } finally { await stop(gw); await stop(omlx); await stop(ollama).catch(() => {}); }
});

test('SSE Anthropic: mảnh cắt giữa chừng vẫn ra chữ', () => {
  const first = pullSse('event: content_block_delta\ndata: {"type":"content_block_delta","delta":{"type":"text_delta","text":"Xin');
  assert.equal(first.events.length, 0);
  const second = pullSse(`${first.rest}"}}\n\n`);
  assert.equal(second.events.length, 1);
  assert.match(second.events[0].data, /Xin/);
});

test('Claude: system tách khỏi messages, ảnh được dịch', () => {
  const ok = toAnthropicBody({
    model: 'claude-haiku-5-5',
    max_tokens: 100,
    messages: [
      { role: 'system', content: 'dịch' },
      { role: 'user', content: 'Hello' },
    ],
  }, 'claude-haiku-5-5');
  assert.equal(ok.body.system, 'dịch');
  assert.deepEqual(ok.body.messages, [{ role: 'user', content: 'Hello' }]);
  assert.equal(ok.body.model, 'claude-haiku-5-5');
  const shaped = toAnthropicBody({
    max_tokens: 10,
    messages: [
      { role: 'system', content: 'json' },
      { role: 'user', content: 'Hi' },
    ],
    response_format: {
      type: 'json_schema',
      json_schema: { name: 'translation', strict: true, schema: { type: 'object', additionalProperties: false } },
    },
  }, 'claude-haiku-5-5');
  assert.equal(shaped.body.output_config.format.type, 'json_schema');
  assert.equal(shaped.body.output_config.format.schema.type, 'object');
  assert.equal(shaped.body.response_format, undefined);
  const image = toAnthropicBody({
    messages: [{ role: 'user', content: [{ type: 'image_url', image_url: { url: 'http://x' } }] }],
  }, 'claude-haiku-5-5');
  assert.deepEqual(image.body.messages, [{ role: 'user', content: [{ type: 'image', source: { type: 'url', url: 'http://x' } }] }]);
});

test('thiếu khóa hoặc model lạ: không gọi upstream', async () => {
  let calls = 0;
  const handle = createHandler({
    load: () => mergeCatalog(null),
    env: {},
    fetchImpl: async () => { calls += 1; throw new Error('không được gọi'); },
  });
  const gw = await gateway(handle);
  try {
    const missing = await call(gw, 'POST', '/v1/chat/completions', {
      model: 'openrouter/free',
      messages: [{ role: 'user', content: 'hi' }],
    });
    assert.equal(missing.status, 401);
    assert.match(missing.json.error.message, /OPENROUTER_API_KEY/);
    const unknown = await call(gw, 'POST', '/v1/chat/completions', {
      model: 'không-có',
      messages: [{ role: 'user', content: 'hi' }],
    });
    assert.equal(unknown.status, 404);
    const image = await call(gw, 'POST', '/v1/chat/completions', {
      model: 'claude-haiku-5-5',
      messages: [{ role: 'user', content: [{ type: 'image_url' }] }],
    });
    // Claude thiếu khóa còn bị chặn trước cả lúc xét content.
    assert.equal(image.status, 401);
    assert.equal(calls, 0);
    const withKey = createHandler({
      load: () => mergeCatalog(null),
      env: { ANTHROPIC_API_KEY: 'sk-ant-test' },
      fetchImpl: async () => { calls += 1; throw new Error('không được gọi'); },
    });
    const gwKey = await gateway(withKey);
    try {
      const refused = await call(gwKey, 'POST', '/v1/chat/completions', {
        model: 'claude-haiku-5-5',
        messages: [{ role: 'user', content: [{ type: 'image_url' }] }],
      });
      assert.equal(refused.status, 400);
      assert.match(refused.json.error.message, /chữ/);
      assert.equal(calls, 0);
    } finally {
      await stop(gwKey);
    }
  } finally {
    await stop(gw);
  }
});

test('khóa trong bộ nhớ thắng biến môi trường, và GET /api/ai không trả khóa', async () => {
  const seen = [];
  const fake = await listen(async (req, res) => {
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    const body = JSON.parse(Buffer.concat(chunks).toString('utf8'));
    seen.push({ auth: req.headers.authorization, model: body.model, title: req.headers['x-title'] });
    res.writeHead(200, { 'content-type': 'application/json' });
    res.end(JSON.stringify({ choices: [{ message: { content: 'Xin chào' }, finish_reason: 'stop' }] }));
  });
  const memory = new Map();
  const handle = createHandler({
    load: () => pointed(origin(fake)),
    memory,
    env: { OPENROUTER_API_KEY: 'env-key', ANTHROPIC_API_KEY: 'env-claude' },
  });
  const gw = await gateway(handle);
  try {
    const saved = await call(gw, 'POST', '/api/ai/keys', { provider: 'openrouter', apiKey: 'mem-key' });
    assert.equal(saved.status, 200);
    const status = await call(gw, 'GET', '/api/ai');
    assert.equal(status.json.providers.find((p) => p.id === 'openrouter').keyFrom, 'memory');
    assert.equal(status.json.providers.find((p) => p.id === 'local').ready, true);
    assert.equal(status.json.providers.find((p) => p.id === 'local').mode, 'local');
    assert.equal(JSON.stringify(status.json).includes('mem-key'), false);
    assert.equal(JSON.stringify(status.json).includes('env-key'), false);
    const chat = await call(gw, 'POST', '/v1/chat/completions', {
      model: 'openrouter/free',
      messages: [{ role: 'user', content: 'hi' }],
    });
    assert.equal(chat.status, 200);
    assert.equal(chat.json.choices[0].message.content, 'Xin chào');
    assert.equal(seen[0].auth, 'Bearer mem-key');
    assert.equal(seen[0].model, 'openrouter/free');
    assert.equal(seen[0].title, 'Dev Buddy');
    await call(gw, 'DELETE', '/api/ai/keys/openrouter');
    const after = await call(gw, 'GET', '/api/ai');
    assert.equal(after.json.providers.find((p) => p.id === 'openrouter').keyFrom, 'env');
  } finally {
    await stop(gw);
    await stop(fake);
  }
});

test('Groq: thiếu khóa thì 401, có khóa thì đúng upstream, OpenRouter không bị chiếm', async () => {
  let groqCalls = 0;
  const groqHits = [];
  const orHits = [];
  const groq = await listen(async (req, res) => {
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    const body = JSON.parse(Buffer.concat(chunks).toString('utf8'));
    groqCalls += 1;
    groqHits.push({
      url: req.url,
      auth: req.headers.authorization,
      title: req.headers['x-title'],
      model: body.model,
    });
    res.writeHead(200, { 'content-type': 'application/json' });
    res.end(JSON.stringify({ choices: [{ message: { content: 'pong' }, finish_reason: 'stop' }] }));
  });
  const or = await listen(async (req, res) => {
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    orHits.push(JSON.parse(Buffer.concat(chunks).toString('utf8')).model);
    res.writeHead(200, { 'content-type': 'application/json' });
    res.end(JSON.stringify({ choices: [{ message: { content: 'or' }, finish_reason: 'stop' }] }));
  });
  const catalog = mergeCatalog({
    providers: [
      { id: 'groq', baseUrl: `${origin(groq)}/v1` },
      { id: 'openrouter', baseUrl: `${origin(or)}/v1` },
    ],
  });
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ai-groq-'));
  const file = path.join(dir, 'ai.json');
  const bare = createHandler({
    load: () => catalog,
    env: {},
    fetchImpl: async () => { groqCalls += 1; throw new Error('không được gọi'); },
  });
  const gwBare = await gateway(bare);
  try {
    const missing = await call(gwBare, 'POST', '/v1/chat/completions', {
      model: 'openai/gpt-oss-120b',
      messages: [{ role: 'user', content: 'hi' }],
    });
    assert.equal(missing.status, 401);
    assert.match(missing.json.error.message, /GROQ_API_KEY/);
    assert.equal(groqCalls, 0);
  } finally {
    await stop(gwBare);
  }
  const gw = await gateway(createHandler({
    file,
    load: () => catalog,
    memory: new Map(),
    env: { GROQ_API_KEY: 'gsk-test', OPENROUTER_API_KEY: 'or-test' },
  }));
  try {
    const chat = await call(gw, 'POST', '/v1/chat/completions', {
      model: 'openai/gpt-oss-120b',
      messages: [{ role: 'user', content: 'hi' }],
    });
    assert.equal(chat.status, 200);
    assert.equal(chat.json.choices[0].message.content, 'pong');
    assert.equal(groqHits[0].url, '/v1/chat/completions');
    assert.equal(groqHits[0].auth, 'Bearer gsk-test');
    assert.equal(groqHits[0].title, undefined);
    assert.equal(groqHits[0].model, 'openai/gpt-oss-120b');
    const kept = await call(gw, 'POST', '/v1/chat/completions', {
      model: 'openrouter/free',
      messages: [{ role: 'user', content: 'hi' }],
    });
    assert.equal(kept.status, 200);
    assert.deepEqual(orHits, ['openrouter/free']);
    assert.equal(groqHits.length, 1);
    const again = await call(gw, 'POST', '/api/ai/nodes', {
      id: 'groq',
      mode: 'key',
      adapter: 'openai',
      baseUrl: 'https://api.groq.com/openai/v1',
      apiKeyEnv: 'GROQ_API_KEY',
      models: [{ id: 'openai/gpt-oss-20b', capabilities: ['language'] }],
    });
    assert.equal(again.status, 409);
    const wiped = await call(gw, 'DELETE', '/api/ai/nodes/groq');
    assert.equal(wiped.status, 400);
  } finally {
    await stop(gw);
    await stop(groq);
    await stop(or);
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('local không gửi khóa, và một cổng thứ hai nhận đúng model của nó', async () => {
  const localHits = [];
  const boxHits = [];
  const local = await listen(async (req, res) => {
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    const body = JSON.parse(Buffer.concat(chunks).toString('utf8'));
    localHits.push({ auth: req.headers.authorization, title: req.headers['x-title'], model: body.model });
    res.writeHead(200, { 'content-type': 'application/json' });
    res.end(JSON.stringify({ choices: [{ message: { content: 'local' }, finish_reason: 'stop' }] }));
  });
  const box = await listen(async (req, res) => {
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    boxHits.push(JSON.parse(Buffer.concat(chunks).toString('utf8')).model);
    res.writeHead(200, { 'content-type': 'application/json' });
    res.end(JSON.stringify({ choices: [{ message: { content: 'clip' }, finish_reason: 'stop' }] }));
  });
  const catalog = mergeCatalog({
    providers: [
      { id: 'local', baseUrl: `${origin(local)}/v1` },
      {
        id: 'box',
        mode: 'local',
        adapter: 'openai',
        baseUrl: `${origin(box)}/v1`,
        models: [{ id: 'box-clip', upstream: 'clip', capabilities: ['video'] }],
      },
    ],
  });
  const gw = await gateway(createHandler({ load: () => catalog, env: {} }));
  try {
    const listed = await call(gw, 'GET', '/v1/models?capability=video');
    assert.deepEqual(listed.json.data.map((m) => m.id), ['box-clip']);
    assert.deepEqual(listed.json.data[0].capabilities, ['video']);
    const lang = await call(gw, 'GET', '/v1/models?capability=language');
    assert.equal(lang.json.data.some((m) => m.id === 'box-clip'), false);
    assert.equal(lang.json.data.some((m) => m.id === 'openrouter/free'), true);
    const via = await call(gw, 'POST', '/v1/chat/completions', {
      model: 'local/llama3.2',
      messages: [{ role: 'user', content: 'hi' }],
    });
    assert.equal(via.status, 200);
    assert.equal(localHits[0].model, 'llama3.2');
    assert.equal(localHits[0].auth, undefined);
    assert.equal(localHits[0].title, undefined);
    const video = await call(gw, 'POST', '/v1/chat/completions', {
      model: 'box-clip',
      messages: [{ role: 'user', content: 'hi' }],
    });
    assert.equal(video.json.choices[0].message.content, 'clip');
    assert.deepEqual(boxHits, ['clip']);
    assert.equal(localHits.length, 1);
  } finally {
    await stop(gw);
    await stop(local);
    await stop(box);
  }
});

test('upstream 429 được trả nguyên, stream gửi byte đầu trước khi nguồn đóng', async () => {
  let release;
  const hold = new Promise((resolve) => { release = resolve; });
  const fake = await listen(async (req, res) => {
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    const body = JSON.parse(Buffer.concat(chunks).toString('utf8'));
    if (body.model === 'busy') {
      res.writeHead(429, { 'content-type': 'application/json' });
      res.end(JSON.stringify({ error: { message: 'hết lượt', code: 429 } }));
      return;
    }
    res.writeHead(200, { 'content-type': 'text/event-stream' });
    res.write('data: {"choices":[{"delta":{"content":"A"}}]}\n\n');
    await hold;
    res.write('data: [DONE]\n\n');
    res.end();
  });
  const catalog = mergeCatalog({
    providers: [{
      id: 'openrouter',
      baseUrl: `${origin(fake)}/v1`,
      models: [
        { id: 'openrouter/free', upstream: 'openrouter/free', capabilities: ['language'] },
        { id: 'busy', upstream: 'busy', capabilities: ['language'] },
      ],
    }],
  });
  const gw = await gateway(createHandler({
    load: () => catalog,
    env: { OPENROUTER_API_KEY: 'k' },
  }));
  try {
    const limited = await call(gw, 'POST', '/v1/chat/completions', {
      model: 'busy',
      messages: [{ role: 'user', content: 'hi' }],
    });
    assert.equal(limited.status, 429);
    assert.match(limited.text, /hết lượt/);

    const res = await fetch(`${origin(gw)}/v1/chat/completions`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({
        model: 'openrouter/free',
        stream: true,
        messages: [{ role: 'user', content: 'hi' }],
      }),
    });
    assert.equal(res.status, 200);
    const reader = res.body.getReader();
    const first = await reader.read();
    assert.match(Buffer.from(first.value).toString('utf8'), /"A"/);
    release();
    let rest = '';
    while (true) {
      const next = await reader.read();
      if (next.done) break;
      rest += Buffer.from(next.value).toString('utf8');
    }
    assert.match(rest, /\[DONE\]/);
  } finally {
    release();
    await stop(gw);
    await stop(fake);
  }
});

test('Claude: body Messages và chữ trả về dạng chat OpenAI, stream đổi delta', async () => {
  const seen = [];
  const fake = await listen(async (req, res) => {
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    const body = JSON.parse(Buffer.concat(chunks).toString('utf8'));
    seen.push({ url: req.url, key: req.headers['x-api-key'], version: req.headers['anthropic-version'], body });
    if (body.stream) {
      res.writeHead(200, { 'content-type': 'text/event-stream' });
      res.write('event: message_start\ndata: {"type":"message_start","message":{"usage":{"input_tokens":9,"cache_read_input_tokens":4,"output_tokens":1}}}\n\n');
      res.write('event: content_block_delta\ndata: {"type":"content_block_delta","delta":{"type":"text_delta","text":"Xin"}}\n\n');
      res.write('event: message_delta\ndata: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":7}}\n\n');
      res.write('event: message_stop\ndata: {"type":"message_stop"}\n\n');
      res.end();
      return;
    }
    res.writeHead(200, { 'content-type': 'application/json' });
    res.end(JSON.stringify({
      id: 'msg_1',
      content: [{ type: 'thinking', thinking: 'bỏ' }, { type: 'text', text: 'Xin chào' }],
      stop_reason: 'end_turn',
      usage: { input_tokens: 10, cache_read_input_tokens: 5, cache_creation_input_tokens: 2, output_tokens: 3 },
    }));
  });
  const gw = await gateway(createHandler({
    load: () => pointed(origin(fake)),
    env: { ANTHROPIC_API_KEY: 'sk-ant-test' },
  }));
  try {
    const chat = await call(gw, 'POST', '/v1/chat/completions', {
      model: 'claude-haiku-5-5',
      max_tokens: 100,
      messages: [
        { role: 'system', content: 'dịch' },
        { role: 'user', content: 'Hello' },
      ],
    });
    assert.equal(chat.status, 200);
    assert.equal(chat.json.choices[0].message.content, 'Xin chào');
    assert.equal(chat.json.model, 'claude-haiku-5-5');
    assert.deepEqual(chat.json.usage, { prompt_tokens: 17, completion_tokens: 3, total_tokens: 20, prompt_tokens_details: { cached_tokens: 5 } });
    assert.equal(seen[0].url, '/v1/messages');
    assert.equal(seen[0].key, 'sk-ant-test');
    assert.equal(seen[0].version, '2026-10-21');
    assert.equal(seen[0].body.system, 'dịch');
    assert.deepEqual(seen[0].body.messages, [{ role: 'user', content: 'Hello' }]);

    const streamed = await call(gw, 'POST', '/v1/chat/completions', {
      model: 'claude-haiku-5-5',
      stream: true,
      messages: [{ role: 'user', content: 'Hello' }],
    });
    assert.equal(streamed.status, 200);
    assert.match(streamed.text, /Xin/);
    assert.match(streamed.text, /\[DONE\]/);
    assert.doesNotMatch(streamed.text, /usage/, 'không xin thì không gửi số token');

    const counted = await call(gw, 'POST', '/v1/chat/completions', {
      model: 'claude-haiku-5-5',
      stream: true,
      stream_options: { include_usage: true },
      messages: [{ role: 'user', content: 'Hello' }],
    });
    const pieces = counted.text.trim().split('\n\n').map((l) => l.slice(6));
    assert.equal(pieces.pop(), '[DONE]');
    const last = JSON.parse(pieces.pop());
    assert.deepEqual(last.choices, []);
    assert.deepEqual(last.usage, { prompt_tokens: 13, completion_tokens: 7, total_tokens: 20, prompt_tokens_details: { cached_tokens: 4 } });
  } finally {
    await stop(gw);
    await stop(fake);
  }
});

test('nguồn im: 504, process vẫn nhận request sau đó', async () => {
  const fake = await listen(async (req) => { await sink(req); });
  const gw = await gateway(createHandler({
    load: () => pointed(origin(fake)),
    env: { OPENROUTER_API_KEY: 'k' },
    patience: { stream: 200, whole: 200 },
  }));
  try {
    const slow = await call(gw, 'POST', '/v1/chat/completions', {
      model: 'openrouter/free',
      messages: [{ role: 'user', content: 'hi' }],
    });
    assert.equal(slow.status, 504);
    const models = await call(gw, 'GET', '/v1/models');
    assert.equal(models.status, 200);
    assert.ok(models.json.data.some((m) => m.id === 'claude-haiku-5-5'));
  } finally {
    await stop(gw);
    await stop(fake);
  }
});

test('body không phải JSON và capability lạ', async () => {
  const gw = await gateway(createHandler({ load: () => mergeCatalog(null), env: {} }));
  try {
    const res = await fetch(`${origin(gw)}/v1/chat/completions`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: 'nope',
    });
    assert.equal(res.status, 400);
    const cap = await call(gw, 'GET', '/v1/models?capability=audio');
    assert.equal(cap.status, 400);
    const localKey = await call(gw, 'POST', '/api/ai/keys', { provider: 'local', apiKey: 'x' });
    assert.equal(localKey.status, 400);
  } finally {
    await stop(gw);
  }
});

test('file ví dụ là JSON hợp lệ và chỉ thêm nguồn, không phá nguồn có sẵn', () => {
  const file = path.join(path.dirname(fileURLToPath(import.meta.url)), '..', 'ai.example.json');
  const doc = JSON.parse(fs.readFileSync(file, 'utf8'));
  const cat = mergeCatalog(doc);
  assert.equal(cat.ignored.length, 0);
  assert.ok(cat.providers.some((p) => p.id === 'box' && p.mode === 'local'));
  assert.ok(cat.providers.some((p) => p.id === 'openrouter' && p.mode === 'key'));
  assert.ok(cat.providers.some((p) => p.id === 'groq' && p.baseUrl === 'https://api.groq.com/openai/v1'));
  assert.equal(findModel(cat, 'openai/gpt-oss-20b').provider.id, 'groq');
  assert.equal(findModel(cat, 'openrouter/free').provider.id, 'openrouter');
  const image = findModel(cat, 'pen');
  assert.ok(image.capabilities.includes('image'));
  assert.equal(image.provider.mode, 'key');
});

test('node mới nằm trên kệ cho tới khi cắm, gỡ thì caller không gọi được, file hỏng không bị ghi đè', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ai-node-'));
  const file = path.join(dir, 'ai.json');
  let calls = 0;
  const handle = createHandler({
    file,
    load: () => loadCatalog(file),
    memory: new Map(),
    env: {},
    fetchImpl: async () => { calls += 1; throw new Error('không được gọi'); },
  });
  const gw = await gateway(handle);
  try {
    const made = await call(gw, 'POST', '/api/ai/nodes', {
      id: 'box',
      mode: 'local',
      adapter: 'openai',
      baseUrl: 'http://127.0.0.1:9/v1',
      plugged: false,
    });
    assert.equal(made.status, 201);
    assert.equal(made.json.plugged, false);
    const listed = await call(gw, 'GET', '/v1/models');
    assert.equal(listed.json.data.some((m) => String(m.id).startsWith('box')), false);
    const status = await call(gw, 'GET', '/api/ai');
    const box = status.json.providers.find((p) => p.id === 'box');
    assert.equal(box.plugged, false);
    assert.equal(box.builtin, false);
    const disk = fs.readFileSync(file, 'utf8');
    assert.equal(disk.includes('apiKey'), false);

    const plugged = await call(gw, 'POST', '/api/ai/nodes/box/plug', { plugged: true });
    assert.equal(plugged.status, 200);
    const via = await call(gw, 'POST', '/v1/chat/completions', {
      model: 'box/clip',
      messages: [{ role: 'user', content: 'hi' }],
    });
    assert.equal(via.status, 502);
    assert.equal(calls, 1);

    const off = await call(gw, 'POST', '/api/ai/nodes/openrouter/plug', { plugged: false });
    assert.equal(off.status, 200);
    calls = 0;
    const hidden = await call(gw, 'POST', '/v1/chat/completions', {
      model: 'openrouter/free',
      messages: [{ role: 'user', content: 'hi' }],
    });
    assert.equal(hidden.status, 404);
    assert.equal(calls, 0);

    const keep = await call(gw, 'DELETE', '/api/ai/nodes/openrouter');
    assert.equal(keep.status, 400);
    const gone = await call(gw, 'DELETE', '/api/ai/nodes/box');
    assert.equal(gone.status, 200);
    const after = await call(gw, 'GET', '/api/ai');
    assert.equal(after.json.providers.some((p) => p.id === 'box'), false);

    fs.writeFileSync(file, '{');
    const refused = await call(gw, 'POST', '/api/ai/nodes', {
      id: 'other',
      mode: 'local',
      adapter: 'openai',
      baseUrl: 'http://127.0.0.1:9/v1',
    });
    assert.equal(refused.status, 400);
    assert.equal(fs.readFileSync(file, 'utf8'), '{');
  } finally {
    await stop(gw);
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('sửa địa chỉ một node, khóa trong body không được ghi ra file', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ai-edit-'));
  const file = path.join(dir, 'ai.json');
  const gw = await gateway(createHandler({
    file,
    load: () => loadCatalog(file),
    memory: new Map(),
    env: {},
  }));
  try {
    const upd = await call(gw, 'POST', '/api/ai/nodes/local', {
      baseUrl: 'http://127.0.0.1:11435/v1',
      apiKey: 'secret-key',
    });
    assert.equal(upd.status, 200);
    const status = await call(gw, 'GET', '/api/ai');
    assert.equal(status.json.providers.find((p) => p.id === 'local').baseUrl, 'http://127.0.0.1:11435/v1');
    const disk = fs.readFileSync(file, 'utf8');
    assert.equal(disk.includes('secret-key'), false);
    assert.equal(disk.includes('apiKey'), false);
    const wiped = await call(gw, 'POST', '/api/ai/nodes/openrouter', { models: [] });
    assert.equal(wiped.status, 400);
    const still = await call(gw, 'GET', '/v1/models');
    assert.ok(still.json.data.some((m) => m.id === 'openrouter/free'));
    const missing = await call(gw, 'POST', '/api/ai/nodes/nope', { baseUrl: 'http://127.0.0.1:1/v1' });
    assert.equal(missing.status, 404);
    const named = await call(gw, 'POST', '/api/ai/nodes/openrouter', { vault: 'OPENROUTER_API_KEY', apiKey: 'secret-key' });
    assert.equal(named.status, 200);
    const namedStatus = await call(gw, 'GET', '/api/ai');
    assert.equal(namedStatus.json.providers.find((p) => p.id === 'openrouter').vault, 'OPENROUTER_API_KEY');
    assert.equal(fs.readFileSync(file, 'utf8').includes('secret-key'), false);
    const badName = await call(gw, 'POST', '/api/ai/nodes/openrouter', { vault: 'not a name' });
    assert.equal(badName.status, 400);
    const cleared = await call(gw, 'POST', '/api/ai/nodes/openrouter', { vault: '' });
    assert.equal(cleared.status, 200);
    assert.equal((await call(gw, 'GET', '/api/ai')).json.providers.find((p) => p.id === 'openrouter').vault, '');
  } finally {
    await stop(gw);
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('GET /api/ai/live: hỏi /models của từng nguồn đang cắm, khóa đi đúng nguồn, không lộ ra', async () => {
  const seen = [];
  const upstream = await listen(async (req, res) => {
    await sink(req);
    seen.push({ url: req.url, auth: req.headers.authorization || null });
    if (req.url === '/v1/models' && req.headers.authorization === 'Bearer sk-live-or') {
      res.writeHead(200, { 'content-type': 'application/json' });
      res.end(JSON.stringify({ data: [{ id: 'b/model', pricing: { prompt: '0', completion: '0' }, architecture: { output_modalities: ['text'] } }, { id: 'a/model', pricing: { prompt: '0.000001', completion: '0' } }, { id: 'a/model' }, { id: 'c/x:free', architecture: { output_modalities: ['text', 'audio'] } }] }));
    } else if (req.url === '/local/v1/models') {
      res.writeHead(200, { 'content-type': 'application/json' });
      res.end(JSON.stringify({ object: 'list', data: [{ id: 'qwen4:latest' }, { id: 'bge-m3:latest' }, { id: 'qwen3-embedding:0.6b' }] }));
    } else if (req.url === '/omlx/v1/models') {
      res.writeHead(200, { 'content-type': 'application/json' });
      res.end(JSON.stringify({ data: [{ id: 'gemma-chat', model_type: 'vlm' }, { id: 'judge', model_type: 'reranker' }, { id: 'embed-story', model_type: 'llm' }] }));
    } else { res.writeHead(500); res.end('lỗi Bearer sk-live-or'); }
  });
  const base = origin(upstream);
  const catalog = mergeCatalog({ providers: [
    { id: 'openrouter', baseUrl: `${base}/v1` },
    { id: 'local', baseUrl: `${base}/local/v1` },
    { id: 'groq', baseUrl: `${base}/groq/v1` },
    { id: 'claude', plugged: false },
    { id: 'omlx', baseUrl: `${base}/omlx/v1` },
  ] });
  const memory = new Map([['openrouter', { apiKey: 'sk-live-or', baseUrl: `${base}/v1` }]]);
  const server = await gateway(createHandler({ load: () => catalog, memory, env: {} }));
  try {
    const r = await call(server, 'GET', '/api/ai/live');
    assert.equal(r.status, 200);
    assert.ok(!r.text.includes('sk-live-or'));
    const by = Object.fromEntries(r.json.providers.map((p) => [p.id, p]));
    assert.deepEqual(by.openrouter.models, ['a/model', 'b/model', 'c/x:free']);
    assert.equal(by.openrouter.total, 3);
    assert.deepEqual(by.openrouter.free, ['b/model', 'c/x:free']);
    assert.deepEqual(by.openrouter.chat, ['b/model']);
    assert.deepEqual(by.local.free, []);
    assert.deepEqual(by.local.models, ['bge-m3:latest', 'qwen3-embedding:0.6b', 'qwen4:latest']);
    assert.deepEqual(by.local.silent, ['bge-m3:latest', 'qwen3-embedding:0.6b']);
    assert.deepEqual(by.omlx.silent, ['judge']);
    assert.deepEqual(by.openrouter.silent, []);
    assert.equal(by.groq.ok, false);
    assert.equal(by.groq.reason, 'no-key');
    assert.equal(by.claude, undefined);
    assert.equal(seen.find((x) => x.url === '/local/v1/models').auth, null);
  } finally { await stop(server); await stop(upstream); }
});

test('GET /api/ai/live: nguồn im thì timeout, nguồn tắt thì unreachable, không treo', async () => {
  const quiet = await listen(() => { /* không trả lời */ });
  const dead = await listen(() => {});
  const deadBase = origin(dead);
  await stop(dead);
  const catalog = mergeCatalog({ providers: [
    { id: 'local', baseUrl: `${origin(quiet)}/v1` },
    { id: 'box', mode: 'local', adapter: 'openai', baseUrl: `${deadBase}/v1`, models: [] },
    { id: 'openrouter', plugged: false }, { id: 'groq', plugged: false }, { id: 'claude', plugged: false }, { id: 'omlx', plugged: false },
  ] });
  const server = await gateway(createHandler({ load: () => catalog, memory: new Map(), env: {}, liveMs: 300 }));
  try {
    const r = await call(server, 'GET', '/api/ai/live');
    const by = Object.fromEntries(r.json.providers.map((p) => [p.id, p]));
    assert.equal(by.local.reason, 'timeout');
    assert.equal(by.box.reason, 'unreachable');
  } finally { await stop(server); await stop(quiet); }
});

test('GET /api/ai/live: mỗi nguồn hỏi một lần rồi giữ 1 giờ, đổi địa chỉ thì hỏi lại', async () => {
  let hits = 0;
  const upstream = await listen(async (req, res) => {
    await sink(req);
    hits += 1;
    res.writeHead(200, { 'content-type': 'application/json' });
    res.end(JSON.stringify({ data: [{ id: 'm' }] }));
  });
  const base = origin(upstream);
  let clock = 1_000_000;
  let catalog = mergeCatalog({ providers: [
    { id: 'local', baseUrl: `${base}/v1` },
    { id: 'openrouter', plugged: false }, { id: 'groq', plugged: false }, { id: 'claude', plugged: false }, { id: 'omlx', plugged: false },
  ] });
  const server = await gateway(createHandler({ load: () => catalog, memory: new Map(), env: {}, now: () => clock }));
  try {
    const first = await call(server, 'GET', '/api/ai/live');
    await Promise.all([call(server, 'GET', '/api/ai/live'), call(server, 'GET', '/api/ai/live')]);
    assert.equal(hits, 1);
    assert.equal(first.json.providers[0].at, 1_000_000);
    assert.equal(first.json.providers[0].next, 1_000_000 + 60 * 60_000);
    clock += 59 * 60_000;
    await call(server, 'GET', '/api/ai/live');
    assert.equal(hits, 1);
    clock += 2 * 60_000;
    await call(server, 'GET', '/api/ai/live');
    assert.equal(hits, 2);
    catalog = mergeCatalog({ providers: [
      { id: 'local', baseUrl: `${base}/other/v1` },
      { id: 'openrouter', plugged: false }, { id: 'groq', plugged: false }, { id: 'claude', plugged: false }, { id: 'omlx', plugged: false },
    ] });
    await call(server, 'GET', '/api/ai/live');
    assert.equal(hits, 3);
  } finally { await stop(server); await stop(upstream); }
});
