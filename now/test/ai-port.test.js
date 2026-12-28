import test from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import http from 'node:http';
import net from 'node:net';
import { setTimeout as sleep } from 'node:timers/promises';
import { toAnthropicBody, fromAnthropic, ClaudeStream } from '../src/ai/anthropic.js';
import { ANTHROPIC_VERSION, mergeCatalog } from '../src/ai/catalog.js';
import { createHandler } from '../src/ai/proxy.js';
import { renameModel } from '../src/ai/sse.js';
import { reqUrl } from '../src/reqpath.js';

/** Cổng AI nhìn từ ngoài, trước một nguồn giả. Cùng những việc với server/src/ai_port_tests.rs. */

const CHAT = '/v1/chat/completions';
const hi = (model, stream, content = 'hi') => ({ model, stream, max_tokens: 50, messages: [{ role: 'user', content }] });
const ev = (data) => `event: ${data.type}\ndata: ${JSON.stringify(data)}\n\n`;
const text = (t) => ev({ type: 'content_block_delta', index: 0, delta: { type: 'text_delta', text: t } });
const sse = (res, headers = {}) => { res.writeHead(200, { 'content-type': 'text/event-stream', ...headers }); res.flushHeaders(); };
const json = (res, body, status = 200, headers = {}) => { res.writeHead(status, { 'content-type': 'application/json', ...headers }); res.end(body); };

/** Nguồn giả và cổng trước nó: Claude, Groq (khóa "sk-port") và Ollama đều ở nguồn này. */
async function setup(t, answer, options = {}) {
  const seen = [];
  const source = http.createServer(async (req, res) => {
    const chunks = [];
    for await (const c of req) chunks.push(c);
    const asked = { url: req.url, headers: req.headers, body: Buffer.concat(chunks).toString('utf8') };
    seen.push(asked);
    await answer(asked, res);
  });
  await once(source.listen(0, '127.0.0.1'), 'listening');
  const base = `http://127.0.0.1:${source.address().port}`;
  const catalog = mergeCatalog({ providers: [
    { id: 'claude', baseUrl: base, models: [{ id: 'claude-haiku-5-5' }, { id: 'pet', upstream: 'claude-opus-5-6' }] },
    { id: 'groq', baseUrl: `${base}/v1` },
    { id: 'local', baseUrl: `${base}/v1` },
  ] });
  const handle = createHandler({ load: () => catalog, memory: new Map(), env: { ANTHROPIC_API_KEY: 'sk-port', GROQ_API_KEY: 'sk-port' }, ...options });
  const port = http.createServer((req, res) => { handle(req, res, reqUrl(req.url)); });
  await once(port.listen(0, '127.0.0.1'), 'listening');
  t.after(() => { for (const s of [port, source]) { s.closeAllConnections(); s.close(); } });
  return { seen, source, port: port.address().port };
}

/** `whole`: câu trả lời tới đúng phần kết, không phải đứt giữa chừng. */
function post(port, path, body, headers = {}) {
  return new Promise((resolve, reject) => {
    const req = http.request({ port, path, method: 'POST', headers, agent: false }, async (res) => {
      let out = '';
      let whole = true;
      res.setEncoding('utf8');
      try { for await (const c of res) out += c; } catch { whole = false; }
      const data = () => out.split('\n').filter((l) => l.startsWith('data: ') && l !== 'data: [DONE]').map((l) => JSON.parse(l.slice(6)));
      resolve({ status: res.statusCode, headers: res.headers, body: out, whole, data, json: () => JSON.parse(out) });
    });
    req.on('error', reject);
    req.end(typeof body === 'string' ? body : JSON.stringify(body));
  });
}

// ── Dịch cho Claude ──

const user = { role: 'user', content: 'x' };
const with_ = (fields) => toAnthropicBody({ messages: [user], ...fields }, 'm');

test('Claude: tools, lời gọi tool và kết quả tool', () => {
  const fn = (name, extra = {}) => ({ type: 'function', function: { name, ...extra } });
  const { body } = toAnthropicBody({
    messages: [
      { role: 'developer', content: 'Use tools.' },
      { role: 'user', content: 'Weather?' },
      { role: 'assistant', content: null, tool_calls: [
        { id: 'a', type: 'function', function: { name: 'w', arguments: '{"c":"Huế"}' } },
        { id: 'b', type: 'function', function: { name: 'now', arguments: '' } },
      ] },
      { role: 'tool', tool_call_id: 'a', content: '30' },
      { role: 'tool', tool_call_id: 'b', content: '' },
      { role: 'user', content: 'So?' },
    ],
    tools: [fn('w', { description: 'd', strict: true, parameters: { type: 'object', properties: { c: { type: 'string' } } } }), fn('now')],
    tool_choice: { type: 'function', function: { name: 'w' } },
    parallel_tool_calls: false,
  }, 'm');
  assert.equal(body.system, 'Use tools.');
  assert.deepEqual(body.messages, [
    { role: 'user', content: 'Weather?' },
    { role: 'assistant', content: [{ type: 'tool_use', id: 'a', name: 'w', input: { c: 'Huế' } }, { type: 'tool_use', id: 'b', name: 'now', input: {} }] },
    { role: 'user', content: [{ type: 'tool_result', tool_use_id: 'a', content: '30' }, { type: 'tool_result', tool_use_id: 'b' }, { type: 'text', text: 'So?' }] },
  ]);
  assert.deepEqual(body.tools, [
    { name: 'w', description: 'd', input_schema: { type: 'object', properties: { c: { type: 'string' } } }, strict: true },
    { name: 'now', input_schema: { type: 'object', properties: {} } },
  ]);
  assert.deepEqual(body.tool_choice, { type: 'tool', name: 'w', disable_parallel_tool_use: true });
  assert.deepEqual(with_({ tools: [fn('w')], tool_choice: 'required' }).body.tool_choice, { type: 'any' });
  for (const bad of [{ tool_choice: 'required' }, { tools: [{ type: 'custom' }] }, { tools: [fn('w')], tool_choice: 'maybe' },
    { messages: [user, { role: 'tool', content: 'x' }] }, { messages: [user, { role: 'assistant', tool_calls: [{ id: 'a', function: { name: 'w', arguments: '{oops' } }] }] }]) {
    assert.ok(with_(bad).error, JSON.stringify(bad));
  }
});

test('Claude: ảnh data: và http, thứ khác thì từ chối', () => {
  const parts = (...content) => with_({ messages: [{ role: 'user', content }] });
  const image = (url) => ({ type: 'image_url', image_url: { url } });
  assert.deepEqual(parts({ type: 'text', text: 'See' }, image('data:image/png;base64,AAA='), image('https://x.io/a.jpg')).body.messages[0].content, [
    { type: 'text', text: 'See' },
    { type: 'image', source: { type: 'base64', media_type: 'image/png', data: 'AAA=' } },
    { type: 'image', source: { type: 'url', url: 'https://x.io/a.jpg' } },
  ]);
  for (const bad of [image('data:image/png,raw'), image('file:///etc/x'), { type: 'input_audio' }]) assert.ok(parts(bad).error);
});

test('Claude: trường khác được dịch, bỏ qua khi vô hại, còn lại từ chối và nêu tên', () => {
  const { body } = with_({ max_tokens: 5, max_completion_tokens: 9, stop: 'END', reasoning_effort: 'none' });
  assert.deepEqual([body.max_tokens, body.stop_sequences, body.output_config], [9, ['END'], { effort: 'low' }]);
  assert.deepEqual(with_({ user: 'me', seed: 7, metadata: {}, temperature: 1, top_p: 1, n: 1, presence_penalty: 0, logprobs: false, logit_bias: {}, top_k: null, response_format: { type: 'text' } }).body,
    { model: 'm', max_tokens: 4000, messages: [user] });
  for (const [name, value] of Object.entries({ temperature: 0.2, top_p: 0.9, n: 2, logprobs: true, top_k: 5, functions: [], audio: {}, web_search_options: {} })) {
    assert.match(with_({ [name]: value }).error, new RegExp(`"${name}"`));
  }
  assert.ok(with_({ response_format: { type: 'json_object' } }).error);
  assert.ok(with_({ reasoning_effort: 'huge' }).error);
});

test('Claude: lý do dừng thật', () => {
  const of = (stop_reason) => {
    const { finish_reason: finish, native_finish_reason: native } = fromAnthropic({ content: [], stop_reason }, 'm').choices[0];
    return [finish, native];
  };
  assert.deepEqual(['end_turn', 'max_tokens', 'tool_use', 'refusal', 'schema_enforcement_failed', 'new_one'].map(of),
    [['stop', undefined], ['length', undefined], ['tool_calls', undefined], ['content_filter', undefined], ['length', 'schema_enforcement_failed'], ['stop', 'new_one']]);
});

test('Claude: stream bị cắt ở từng byte vẫn ra như nhau', () => {
  const all = Buffer.from((text('Huế ơi') + ev({ type: 'message_delta', delta: { stop_reason: 'end_turn' } }) + ev({ type: 'message_stop' })).replaceAll('\n', '\r\n'));
  const one = new ClaudeStream('m', false);
  const want = one.feed(all) + one.close();
  const small = new ClaudeStream('m', false);
  let got = '';
  for (const b of all) got += small.feed(Uint8Array.of(b));
  assert.equal(got + small.close(), want);
  assert.ok(want.includes('Huế ơi') && want.endsWith('data: [DONE]\n\n'));
});

test('đổi tên model mà không đổi ký tự nào khác', () => {
  const s = '{"n":1.0e2, "a":{"model":"x"}, "model" : "p\\"et","s":"\\\\","t":["model","x"],"mod\\u0065l":"y","9":1,"1":12345678901234567890}';
  assert.equal(renameModel(s, 'new'), s.replace('"p\\"et"', '"new"').replace('"y"', '"new"'));
});

// ── Qua cổng ──

test('Claude stream có tool: đủ chữ, đủ arguments, đúng lý do dừng', async (t) => {
  const { port, seen } = await setup(t, (_, res) => {
    sse(res, { 'request-id': 'req_7' });
    const tool = (index, id, name) => ev({ type: 'content_block_start', index, content_block: { type: 'tool_use', id, name, input: {} } });
    const args = (partial_json) => ev({ type: 'content_block_delta', index: 2, delta: { type: 'input_json_delta', partial_json } });
    res.end(ev({ type: 'message_start', message: { usage: { input_tokens: 9, output_tokens: 1 } } }) + ev({ type: 'ping' })
      + ev({ type: 'content_block_delta', index: 0, delta: { type: 'thinking_delta', thinking: 'hmm' } }) + text('Để xem')
      + tool(2, 't1', 'w') + args('') + args('{"c":') + args('"Huế"}') + ev({ type: 'content_block_stop', index: 2 })
      + tool(3, 't2', 'now') + ev({ type: 'content_block_stop', index: 3 })
      + ev({ type: 'message_delta', delta: { stop_reason: 'tool_use' }, usage: { output_tokens: 7 } }) + ev({ type: 'message_stop' }));
  });
  const r = await post(port, CHAT, { ...hi('pet', true), stream_options: { include_usage: true }, tools: [{ type: 'function', function: { name: 'w' } }] });
  assert.ok(r.whole && r.body.endsWith('data: [DONE]\n\n') && r.body.includes(': ping\n\n') && !r.body.includes('hmm'));
  assert.equal(r.headers['x-request-id'], 'req_7');
  const args = ['', ''];
  const names = [];
  let said = '';
  for (const { delta } of r.data().flatMap((d) => d.choices)) {
    said += delta.content ?? '';
    for (const c of delta.tool_calls ?? []) {
      args[c.index] += c.function.arguments;
      if (c.function.name) names.push(c.function.name);
    }
  }
  assert.deepEqual([said, args, names], ['Để xem', ['{"c":"Huế"}', '{}'], ['w', 'now']]);
  assert.equal(r.data().at(-2).choices[0].finish_reason, 'tool_calls');
  assert.equal(r.data().at(-1).usage.total_tokens, 16);
  assert.equal(JSON.parse(seen[0].body).model, 'claude-opus-5-6');
  assert.equal(seen[0].headers['x-api-key'], 'sk-port');
});

test('Claude báo lỗi hay ngắt giữa stream: caller thấy, không có [DONE]', async (t) => {
  let tail;
  const { port } = await setup(t, (_, res) => { sse(res); res.write(text('half')); tail(res); });
  const error = ev({ type: 'error', error: { type: 'overloaded_error', message: 'Overloaded' } });
  for (const [how, want] of [
    [(res) => res.end(error), { message: 'Overloaded', type: 'upstream_error', code: 'overloaded_error' }],
    [(res) => res.end(), { message: 'Claude ngắt giữa chừng, câu trả lời chưa trọn.', type: 'upstream_cut' }],
    [(res) => setTimeout(() => res.destroy(), 50), { message: 'Claude ngắt giữa chừng, câu trả lời chưa trọn.', type: 'upstream_cut' }],
  ]) {
    tail = how;
    const r = await post(port, CHAT, hi('claude-haiku-5-5', true));
    assert.ok(r.whole && r.body.includes('half') && !r.body.includes('[DONE]'));
    assert.deepEqual(r.data().at(-1).error, want);
    assert.equal(r.data().at(-1).choices[0].finish_reason, 'error');
  }
});

test('Claude một cục: tool, ảnh, max_completion_tokens; thứ không dịch được thì không tới nguồn', async (t) => {
  const { port, seen } = await setup(t, (_, res) => json(res, JSON.stringify({ id: 'msg_1', content: [{ type: 'thinking', thinking: 'x' }, { type: 'tool_use', id: 't1', name: 'w', input: { c: 1 } }], stop_reason: 'tool_use' }), 200, { 'request-id': 'req_1' }));
  const r = await post(port, CHAT, { model: 'claude-haiku-5-5', max_completion_tokens: 70, messages: [{ role: 'user', content: [{ type: 'image_url', image_url: { url: 'data:image/png;base64,AAA=' } }] }] });
  assert.deepEqual(r.json().choices[0], { index: 0, message: { role: 'assistant', content: null, tool_calls: [{ id: 't1', type: 'function', function: { name: 'w', arguments: '{"c":1}' } }] }, finish_reason: 'tool_calls' });
  assert.equal(r.headers['x-request-id'], 'req_1');
  assert.equal(JSON.parse(seen[0].body).max_tokens, 70);
  const no = await post(port, CHAT, { ...hi('claude-haiku-5-5', false), temperature: 0.2 });
  assert.equal(no.status, 400);
  assert.match(no.json().error.message, /temperature/);
  assert.equal(seen.length, 1);
});

test('trả lời lâu thì được, im lâu thì không', async (t) => {
  const patience = { stream: 400, whole: 900 };
  let answer;
  const { port } = await setup(t, (asked, res) => answer(asked, res), { patience });
  // Tổng gấp bốn giới hạn, chưa lúc nào im quá một phần tư.
  answer = async (_, res) => {
    sse(res);
    for (let i = 0; i < 16; i += 1) { await sleep(100); res.write(`data: {"n":${i}}\n\n`); }
    res.end();
  };
  let r = await post(port, CHAT, hi('local/m', true));
  assert.ok(r.whole && r.data().length === 16);

  answer = (_, res) => { sse(res); res.write(text('A')); };
  r = await post(port, CHAT, hi('claude-haiku-5-5', true));
  assert.equal(r.data().at(-1).error.type, 'timeout');
  assert.ok(!r.body.includes('[DONE]'));
  r = await post(port, '/v1/messages', hi('claude-haiku-5-5', true));
  assert.ok(!r.whole && r.body.endsWith('event: error\ndata: {"type":"error","error":{"type":"timeout_error","message":"Claude không trả lời kịp."}}\n\n'), r.body);
  r = await post(port, CHAT, hi('local/m', true));
  assert.ok(!r.whole && r.data().at(-1).error);

  // Im từ đầu: 504. Câu trả lời một cục được chờ lâu hơn stream.
  answer = async (asked, res) => { if (!asked.body.includes('never')) { await sleep(600); json(res, '{}'); } };
  assert.equal((await post(port, CHAT, hi('local/m', true))).status, 504);
  assert.equal((await post(port, CHAT, hi('local/m', false))).status, 200);
  r = await post(port, '/v1/messages', hi('claude-haiku-5-5', false, 'never'));
  assert.deepEqual([r.status, r.json().error.type], [504, 'timeout_error']);
});

test('nguồn ngắt giữa chừng: không được giống câu trả lời trọn', async (t) => {
  const { port } = await setup(t, (asked, res) => {
    res.writeHead(200, { 'content-type': JSON.parse(asked.body).stream ? 'text/event-stream' : 'application/json', 'content-length': 999 });
    res.write('data: {}\n\n');
    setTimeout(() => res.destroy(), 50);
  });
  const r = await post(port, CHAT, hi('local/m', true));
  assert.deepEqual([r.whole, r.body], [false, 'data: {}\n\n']);
  assert.equal((await post(port, CHAT, hi('local/m', false))).status, 502);
});

test('body lớn đi nguyên vẹn, quá giới hạn thì 413 đọc được', async (t) => {
  const { port, seen } = await setup(t, (_, res) => json(res, '{}'), { bodyLimit: 20_000_000 });
  const body = `{ "x": 1.0, "model":"local/m",  "messages":[{"role":"user","content":"${'a\\"\\\\é@%\\n'.repeat(1_300_000)}"}]}`;
  assert.equal((await post(port, CHAT, body)).status, 200);
  assert.ok(seen[0].body === body.replace('local/m', 'm'), 'body bị đổi trên đường');
  for (const [path, type] of [[CHAT, 'proxy_error'], ['/v1/messages', 'request_too_large']]) {
    for (const headers of [{}, { 'transfer-encoding': 'chunked' }]) {
      const r = await post(port, path, body + body, headers);
      assert.equal(r.status, 413);
      assert.equal(r.json().error.type, type);
      assert.match(r.json().error.message, /20 MB/);
    }
  }
  assert.equal(seen.length, 1);
});

test('header giúp caller được chuyển về, cổng không tự thử lại', async (t) => {
  const help = { 'retry-after': '7', 'x-should-retry': 'true', 'x-ratelimit-remaining-tokens': '0', 'anthropic-ratelimit-tokens-reset': 'soon', 'request-id': 'req_9' };
  const { port, seen } = await setup(t, (_, res) => json(res, '{"type":"error","error":{"type":"rate_limit_error","message":"slow down"}}', 429, { ...help, 'set-cookie': 'a=b' }));
  const ways = [[CHAT, 'claude-haiku-5-5'], [CHAT, 'openai/gpt-oss-20b'], [CHAT, 'local/m'], ['/v1/messages', 'claude-haiku-5-5'], ['/v1/embeddings', 'local/m']];
  for (const [path, model] of ways) {
    const r = await post(port, path, hi(model, true));
    assert.equal(r.status, 429);
    for (const [k, v] of Object.entries(help)) assert.equal(r.headers[k], v, `${model} ${k}`);
    assert.equal(r.headers['set-cookie'], undefined);
    assert.match(r.body, /slow down/);
  }
  assert.equal(seen.length, ways.length);
});

test('caller bỏ đi thì nguồn dừng, kể cả trước chữ đầu', async (t) => {
  const { port, source } = await setup(t, (asked, res) => {
    if (asked.body.includes('begin')) { sse(res); res.write('data: {}\n\n'); }
    res.on('close', () => source.emit('left'));
    source.emit('asked');
  });
  for (const [path, model, words] of [[CHAT, 'local/m', 'wait'], [CHAT, 'local/m', 'begin'], [CHAT, 'claude-haiku-5-5', 'wait'], ['/v1/messages', 'claude-haiku-5-5', 'wait']]) {
    for (const stream of [true, false]) {
      const signal = AbortSignal.timeout(3000);
      const asked = once(source, 'asked', { signal });
      const left = once(source, 'left', { signal });
      const body = JSON.stringify(hi(model, stream, words));
      const socket = net.connect(port, '127.0.0.1');
      socket.write(`POST ${path} HTTP/1.1\r\nHost: x\r\nContent-Length: ${body.length}\r\n\r\n${body}`);
      await asked;
      await sleep(30);
      socket.destroy();
      await left;
    }
  }
});

test('/v1/messages đi nguyên vẹn, chỉ thay khóa và tên model', async (t) => {
  const answer = ev({ type: 'message_start', message: { model: 'claude-opus-5-6' } }) + ev({ type: 'content_block_delta', index: 0, delta: { type: 'signature_delta', signature: 'Eq==' } }) + ev({ type: 'message_stop' });
  const { port, seen } = await setup(t, (asked, res) => {
    if (JSON.parse(asked.body).stream) { sse(res, { 'request-id': 'req_2' }); res.end(answer); } else json(res, '{"input_tokens": 12}');
  });
  const body = '{"max_tokens":9, "model" : "pet","stream":true,"thinking":{"type":"adaptive"},"tools":[{"name":"model","input_schema":{"model":"pet"}}],"n":1.0e2}';
  let r = await post(port, '/v1/messages?beta=true&x=1', body, { 'x-api-key': 'sk-caller', authorization: 'Bearer sk-caller', cookie: 'c=1', 'anthropic-version': '2023-06-01', 'anthropic-beta': ['one-1', 'two-2'] });
  assert.ok(r.whole && r.status === 200 && r.body === answer);
  assert.equal(r.headers['request-id'], 'req_2');
  assert.equal(seen[0].body, body.replace('"pet"', '"claude-opus-5-6"'));
  assert.equal(seen[0].url, '/v1/messages?beta=true');
  const h = seen[0].headers;
  assert.deepEqual([h['x-api-key'], h['anthropic-version'], h['anthropic-beta'], h.authorization, h.cookie], ['sk-port', '2023-06-01', 'one-1, two-2', undefined, undefined]);

  r = await post(port, '/v1/messages/count_tokens', hi('pet'));
  assert.deepEqual([r.status, r.body], [200, '{"input_tokens": 12}']);
  assert.deepEqual([seen[1].url, seen[1].headers['anthropic-version']], ['/v1/messages/count_tokens', ANTHROPIC_VERSION]);

  for (const [path, model, status, type] of [['/v1/messages', 'local/m', 400, 'invalid_request_error'], ['/v1/messages', 'nope', 404, 'not_found_error'], ['/v1/messages/batches', 'pet', 404, 'not_found_error']]) {
    r = await post(port, path, hi(model, false));
    assert.deepEqual([r.status, r.json().type, r.json().error.type], [status, 'error', type]);
  }
  assert.equal(seen.length, 2);
  const bare = await setup(t, () => {}, { env: {} });
  assert.equal((await post(bare.port, '/v1/messages', hi('pet', false))).json().error.type, 'authentication_error');
});

test('/v1/embeddings đi thẳng tới nguồn kiểu OpenAI', async (t) => {
  const { port, seen } = await setup(t, (_, res) => json(res, '{"data":[{"embedding":[0.10]}]}'));
  const r = await post(port, '/v1/embeddings', '{"model":"local/bge","input":["a"]}');
  assert.deepEqual([r.status, r.body, seen[0].url, seen[0].body], [200, '{"data":[{"embedding":[0.10]}]}', '/v1/embeddings', '{"model":"bge","input":["a"]}']);
  assert.equal((await post(port, '/v1/embeddings', { model: 'pet', input: 'a' })).status, 400);
});
