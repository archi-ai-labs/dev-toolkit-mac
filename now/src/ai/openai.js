import { once } from 'node:events';
import { sendJson } from './http.js';

/**
 * Chuyển nguyên body OpenAI sang một cổng đã hiểu /chat/completions.
 * Đổi mỗi trường `model` sang tên upstream. Không gắn Authorization khi không có khóa
 * — nguồn local đi cửa này và không được nhận header khóa rỗng.
 * Byte SSE được viết ra ngay khi upstream gửi, không chờ hết stream.
 */
export async function forwardOpenAI(res, { url, body, apiKey, timeoutMs, extraHeaders, fetchImpl }) {
  const headers = { 'content-type': 'application/json', ...extraHeaders };
  if (apiKey) headers.authorization = `Bearer ${apiKey}`;
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), timeoutMs);
  let upstream;
  try {
    upstream = await fetchImpl(url, {
      method: 'POST',
      headers,
      body: JSON.stringify(body),
      signal: ctrl.signal,
    });
  } catch (err) {
    clearTimeout(timer);
    const timedOut = err.name === 'AbortError' || err.name === 'TimeoutError';
    sendJson(res, timedOut ? 504 : 502, {
      error: {
        message: timedOut ? 'Nguồn không trả lời kịp.' : 'Không nối được tới nguồn.',
        type: timedOut ? 'timeout' : 'upstream_unreachable',
      },
    });
    return;
  }

  const stream = body.stream === true;
  const ctype = upstream.headers.get('content-type') || '';
  try {
    if (stream && upstream.ok && ctype.includes('text/event-stream') && upstream.body) {
      res.writeHead(upstream.status, {
        'content-type': 'text/event-stream; charset=utf-8',
        'cache-control': 'no-cache',
      });
      const reader = upstream.body.getReader();
      while (true) {
        const { done, value } = await reader.read();
        if (done) break;
        if (!res.write(Buffer.from(value))) await once(res, 'drain');
      }
      res.end();
      return;
    }
    const buf = Buffer.from(await upstream.arrayBuffer());
    const type = ctype || 'application/json; charset=utf-8';
    res.writeHead(upstream.status, { 'content-type': type, 'content-length': buf.length, 'cache-control': 'no-store' });
    res.end(buf);
  } finally {
    clearTimeout(timer);
  }
}
