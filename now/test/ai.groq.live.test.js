import test from 'node:test';
import assert from 'node:assert/strict';
import { mergeCatalog } from '../src/ai/catalog.js';
import { createHandler } from '../src/ai/proxy.js';
import { reqUrl } from '../src/reqpath.js';
import http from 'node:http';

/**
 * Một request thật tới Groq, chỉ khi máy có GROQ_API_KEY.
 * Prompt ngắn, model Qwen với reasoning_effort none, để khỏi đốt hạn mức free của GPT-OSS
 * (mặc định medium). 429 vẫn là cổng đã tới Groq: test ghi nhận và không gọi lại.
 */

const key = process.env.GROQ_API_KEY || '';

function listen(fn) {
  const server = http.createServer(fn);
  return new Promise((resolve) => server.listen(0, '127.0.0.1', () => resolve(server)));
}

test('Groq thật: một câu ngắn qua cổng', { skip: key ? false : 'không có GROQ_API_KEY' }, async () => {
  const handle = createHandler({
    load: () => mergeCatalog(null),
    memory: new Map(),
    env: { GROQ_API_KEY: key },
  });
  const gw = await listen((req, res) => {
    handle(req, res, reqUrl(req.url)).catch((err) => {
      if (!res.headersSent) {
        res.writeHead(500, { 'content-type': 'text/plain; charset=utf-8' });
        res.end(err.stack || String(err));
      } else if (!res.writableEnded) res.end();
    });
  });
  try {
    const port = gw.address().port;
    const res = await fetch(`http://127.0.0.1:${port}/v1/chat/completions`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({
        model: 'qwen/qwen3.8-27b',
        max_tokens: 16,
        reasoning_effort: 'none',
        messages: [{ role: 'user', content: 'Reply with the single word pong.' }],
      }),
    });
    const text = await res.text();
    assert.notEqual(text.includes(key), true);
    if (res.status === 429) {
      assert.match(text, /429|rate|limit/i);
      return;
    }
    assert.equal(res.status, 200, text.slice(0, 300));
    const json = JSON.parse(text);
    const content = json.choices?.[0]?.message?.content;
    assert.equal(typeof content, 'string');
    assert.ok(content.trim().length > 0);
  } finally {
    gw.closeAllConnections?.();
    await new Promise((resolve) => gw.close(() => resolve()));
  }
});
