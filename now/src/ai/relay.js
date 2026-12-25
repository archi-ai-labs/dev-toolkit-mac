import { once } from 'node:events';
import http from 'node:http';
import https from 'node:https';
import { Readable } from 'node:stream';
import { ClaudeStream, fromAnthropic } from './anthropic.js';
import { expose } from './http.js';

const CONNECT_MS = 15_000;

/**
 * Như fetch, nhưng không tự bỏ cuộc: fetch của Node dừng sau 5 phút im và không cho đổi. Không đi theo redirect.
 * Mỗi yêu cầu một kết nối mới: kết nối cũ có thể vừa bị nguồn đóng, và cổng không tự gửi lại.
 */
export function plainFetch(url, { method, headers, body, signal }) {
  return new Promise((resolve, reject) => {
    const secure = url.startsWith('https:');
    const options = { method, headers: { ...headers, 'content-length': Buffer.byteLength(body) }, signal, agent: false };
    const req = (secure ? https : http).request(url, options, (res) => {
      const bare = [204, 205, 304].includes(res.statusCode);
      if (bare) res.resume();
      const pairs = [];
      for (let i = 0; i < res.rawHeaders.length; i += 2) pairs.push([res.rawHeaders[i], res.rawHeaders[i + 1]]);
      resolve(new Response(bare ? null : Readable.toWeb(res), { status: res.statusCode, headers: pairs }));
    });
    const connecting = setTimeout(() => req.destroy(Object.assign(new Error('connect timeout'), { code: 'ETIMEDOUT' })), CONNECT_MS);
    req.on('socket', (socket) => socket.once(secure ? 'secureConnect' : 'connect', () => clearTimeout(connecting)));
    req.on('close', () => clearTimeout(connecting));
    req.on('error', reject);
    req.end(body);
  });
}

/** Header của nguồn mà SDK làm theo hoặc cho xem: khi nào thử lại, còn bao nhiêu lượt, là yêu cầu nào. */
function passedOn(headers) {
  const out = {};
  for (const [name, value] of headers) {
    if (['retry-after', 'retry-after-ms', 'x-should-retry', 'request-id', 'x-request-id'].includes(name)
      || name.includes('ratelimit') || name.startsWith('anthropic-')) out[name] = value;
  }
  return out;
}

/** Lỗi theo dạng của Claude, để SDK Anthropic đọc được. */
export function claudeError(status, message) {
  const type = { 401: 'authentication_error', 404: 'not_found_error', 413: 'request_too_large', 504: 'timeout_error' }[status]
    || (status >= 500 ? 'api_error' : 'invalid_request_error');
  return { type: 'error', error: { type, message } };
}

/**
 * Gửi một yêu cầu tới nguồn và chuyển câu trả lời về ngay khi nó tới.
 * `body`: chữ JSON gửi đi.
 * `silenceMs`: nguồn được im lâu nhất bao lâu, trước byte đầu và giữa hai mẩu. Cả câu trả lời thì không giới hạn.
 * `translate`: { model, counting } khi caller nói kiểu OpenAI còn nguồn là Claude.
 * `native`: caller nói kiểu của Claude. `claude`: nguồn là Claude.
 * Caller bỏ đi lúc nào thì nguồn dừng lúc đó.
 */
export async function relay(res, { url, headers, body, stream, silenceMs, claude, native, translate, fetchImpl }) {
  const ctrl = new AbortController();
  let gone = false;
  let silent = false;
  const leave = () => {
    if (res.writableFinished) return;
    gone = true;
    ctrl.abort();
  };
  res.on('close', leave);
  /** Chỉ đếm lúc chờ nguồn, không đếm lúc chờ caller đọc. */
  const wait = async (promise) => {
    const timer = setTimeout(() => { silent = true; ctrl.abort(); }, silenceMs);
    try { return await promise; } finally { clearTimeout(timer); }
  };
  const late = () => expose(504, claude ? 'Claude không trả lời kịp.' : 'Nguồn không trả lời kịp.', 'timeout');

  try {
    let up;
    try {
      up = await wait(fetchImpl(url, { method: 'POST', headers, body, signal: ctrl.signal }));
    } catch (err) {
      if (gone) return;
      throw silent || err.code === 'ETIMEDOUT' ? late() : expose(502, claude ? 'Không nối được tới Claude.' : 'Không nối được tới nguồn.', 'upstream_unreachable');
    }
    const extra = passedOn(up.headers);
    if (translate && extra['request-id']) extra['x-request-id'] ??= extra['request-id']; // chỗ SDK OpenAI tìm
    const ctype = up.headers.get('content-type') || '';
    const reader = up.body?.getReader();
    const next = async () => {
      const { done, value } = reader ? await wait(reader.read()) : { done: true };
      return done ? null : value;
    };

    if (stream && up.ok && (translate || ctype.includes('text/event-stream'))) {
      res.writeHead(translate ? 200 : up.status, { ...extra, 'content-type': 'text/event-stream; charset=utf-8', 'cache-control': 'no-cache' });
      const said = translate ? new ClaudeStream(translate.model, translate.counting) : null;
      const put = async (piece) => {
        if (piece.length && !res.write(piece)) await once(res, 'drain', { signal: ctrl.signal });
      };
      try {
        for (let piece = await next(); piece; piece = await next()) await put(said ? said.feed(piece) : piece);
        if (said) await put(said.close());
      } catch (err) {
        if (gone) return;
        if (said) await put(silent ? said.fail(late().message, 'timeout') : said.close());
        else {
          // Đúng dạng của nguồn thì bị cắt là đứt kết nối, như khi không có cổng. Riêng chuyện nguồn im
          // chỉ cổng biết, nên nói ra trước.
          if (silent) {
            const { message, type } = late();
            const error = native ? claudeError(504, message) : { error: { message, type } };
            await new Promise((done) => { res.write(`\n\n${native ? 'event: error\n' : ''}data: ${JSON.stringify(error)}\n\n`, done); });
          }
          throw err;
        }
      }
      res.end();
      return;
    }

    const pieces = [];
    try {
      for (let piece = await next(); piece; piece = await next()) pieces.push(piece);
    } catch {
      if (gone) return;
      throw silent ? late() : expose(502, 'Nguồn ngắt giữa chừng, câu trả lời chưa trọn.', 'upstream_cut');
    }
    const raw = Buffer.concat(pieces);
    const send = (type, buf) => {
      res.writeHead(up.status, { ...extra, 'content-type': type, 'content-length': buf.length, 'cache-control': 'no-store' });
      res.end(buf);
    };
    if (!translate) {
      send(ctype || 'application/json; charset=utf-8', raw);
      return;
    }
    let json = null;
    try { json = JSON.parse(raw.toString('utf8')); } catch { /* báo ở dưới */ }
    let answer;
    if (up.ok) {
      if (!json) throw expose(502, 'Claude trả lời không đọc được.', 'bad_reply');
      answer = fromAnthropic(json, translate.model);
    } else {
      const { message, type } = json?.error || {};
      answer = { error: { message: message || `Claude trả HTTP ${up.status}.`, type: 'upstream_error', ...(type ? { code: type } : {}) } };
    }
    send('application/json; charset=utf-8', Buffer.from(JSON.stringify(answer)));
  } finally {
    res.off('close', leave);
    ctrl.abort(); // xong hay hỏng thì cũng không để nguồn chạy tiếp
  }
}
