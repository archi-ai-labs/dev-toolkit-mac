import { sendJson } from './http.js';
import { openaiChunk, pullSse } from './sse.js';

/** Gộp content OpenAI thành chữ. Phần không phải chữ thì từ chối, khỏi nuốt im. */
export function textOf(content) {
  if (typeof content === 'string') return { text: content };
  if (!Array.isArray(content)) return { error: 'content không đọc được' };
  let text = '';
  for (const part of content) {
    if (typeof part === 'string') { text += part; continue; }
    if (part && part.type === 'text' && typeof part.text === 'string') { text += part.text; continue; }
    return { error: 'Adapter Claude hiện chỉ nhận nội dung chữ.' };
  }
  return { text };
}

/** OpenAI chat → body Messages API. System tách ra khỏi mảng messages. */
export function toAnthropicBody(openai, upstreamModel) {
  const messages = Array.isArray(openai.messages) ? openai.messages : null;
  if (!messages) return { error: 'Thiếu messages.' };
  const system = [];
  const out = [];
  for (const message of messages) {
    const role = message?.role;
    const piece = textOf(message?.content);
    if (piece.error) return piece;
    if (role === 'system') {
      if (piece.text) system.push(piece.text);
      continue;
    }
    if (role !== 'user' && role !== 'assistant') {
      return { error: `Role "${role}" không dùng được với Claude.` };
    }
    if (!piece.text) continue;
    const prev = out[out.length - 1];
    if (prev && prev.role === role) prev.content += `\n${piece.text}`;
    else out.push({ role, content: piece.text });
  }
  if (!out.length || out[0].role !== 'user') return { error: 'Claude cần tin nhắn đầu là user.' };
  const body = {
    model: upstreamModel,
    max_tokens: Number(openai.max_tokens) > 0 ? Number(openai.max_tokens) : 4000,
    messages: out,
  };
  if (system.length) body.system = system.join('\n\n');
  if (openai.stream === true) body.stream = true;
  const schema = openai.response_format?.type === 'json_schema'
    ? openai.response_format.json_schema?.schema
    : null;
  if (schema && typeof schema === 'object') {
    body.output_config = { format: { type: 'json_schema', schema } };
  }
  return { body };
}

export function fromAnthropic(json, publicModel) {
  const blocks = Array.isArray(json.content) ? json.content : [];
  const text = blocks.filter((b) => b && b.type === 'text').map((b) => b.text || '').join('');
  const finish = json.stop_reason === 'max_tokens' ? 'length' : json.stop_reason === 'refusal' ? 'content_filter' : 'stop';
  return {
    id: json.id || 'chatcmpl-local',
    object: 'chat.completion',
    model: publicModel,
    choices: [{ index: 0, message: { role: 'assistant', content: text }, finish_reason: finish }],
    ...(json.usage ? { usage: openaiUsage(json.usage) } : {}),
  };
}

/** Số token của Claude theo dạng OpenAI: prompt gộp cả phần đọc và ghi cache. */
export function openaiUsage(u) {
  const n = (v) => (Number.isFinite(v) && v > 0 ? v : 0);
  const read = n(u.cache_read_input_tokens);
  const input = n(u.input_tokens) + read + n(u.cache_creation_input_tokens);
  const output = n(u.output_tokens);
  return {
    prompt_tokens: input,
    completion_tokens: output,
    total_tokens: input + output,
    prompt_tokens_details: { cached_tokens: read },
  };
}

function chunkLine(payload) {
  return `data: ${payload}\n\n`;
}

/** Một event Anthropic → các dòng SSE OpenAI. message_stop thành [DONE]. */
export function anthropicDeltas(event) {
  let json;
  try { json = JSON.parse(event.data); } catch { return []; }
  if (json.type === 'content_block_delta' && json.delta?.type === 'text_delta' && json.delta.text) {
    return [chunkLine(openaiChunk(json.delta.text, event.model))];
  }
  if (json.type === 'message_stop' || event.event === 'message_stop') return [chunkLine('[DONE]')];
  return [];
}

/** Gom số token từ message_start và message_delta. Sự kiện sau đè số của sự kiện trước. */
export function usageSoFar(event, before) {
  if (!event.data.includes('"usage"')) return before;
  let json;
  try { json = JSON.parse(event.data); } catch { return before; }
  const usage = json.usage || json.message?.usage;
  return usage ? { ...before, ...usage } : before;
}

/** Mẩu cuối mang số token, đúng dạng OpenAI: choices rỗng. */
export function usageChunk(usage, model) {
  return JSON.stringify({ id: 'chatcmpl-local', object: 'chat.completion.chunk', model, choices: [], usage: openaiUsage(usage) });
}

export async function forwardAnthropic(res, { url, body, apiKey, apiVersion, timeoutMs, publicModel, fetchImpl, includeUsage = false }) {
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), timeoutMs);
  let upstream;
  try {
    upstream = await fetchImpl(url, {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        'x-api-key': apiKey,
        'anthropic-version': apiVersion,
      },
      body: JSON.stringify(body),
      signal: ctrl.signal,
    });
  } catch (err) {
    clearTimeout(timer);
    const timedOut = err.name === 'AbortError' || err.name === 'TimeoutError';
    sendJson(res, timedOut ? 504 : 502, {
      error: {
        message: timedOut ? 'Claude không trả lời kịp.' : 'Không nối được tới Claude.',
        type: timedOut ? 'timeout' : 'upstream_unreachable',
      },
    });
    return;
  }

  try {
    if (!upstream.ok) {
      const raw = await upstream.text();
      let message = `Claude trả HTTP ${upstream.status}.`;
      try { message = JSON.parse(raw).error?.message || message; } catch { /* giữ câu HTTP */ }
      sendJson(res, upstream.status, { error: { message, type: 'upstream_error' } });
      return;
    }
    if (body.stream === true && upstream.body) {
      res.writeHead(200, { 'content-type': 'text/event-stream; charset=utf-8', 'cache-control': 'no-cache' });
      const reader = upstream.body.getReader();
      const decoder = new TextDecoder();
      let pending = '';
      let doneSent = false;
      let usage = null;
      const write = (line) => {
        if (line === chunkLine('[DONE]')) {
          if (doneSent) return;
          if (includeUsage && usage) res.write(chunkLine(usageChunk(usage, publicModel)));
          doneSent = true;
        }
        res.write(line);
      };
      const pass = (event) => {
        if (includeUsage) usage = usageSoFar(event, usage);
        for (const line of anthropicDeltas({ ...event, model: publicModel })) write(line);
      };
      while (true) {
        const { done, value } = await reader.read();
        if (done) break;
        pending += decoder.decode(value, { stream: true });
        const pulled = pullSse(pending);
        pending = pulled.rest;
        pulled.events.forEach(pass);
      }
      if (pending.trim()) {
        const pulled = pullSse(`${pending}\n\n`);
        pulled.events.forEach(pass);
      }
      write(chunkLine('[DONE]'));
      res.end();
      return;
    }
    const json = await upstream.json();
    sendJson(res, 200, fromAnthropic(json, publicModel));
  } finally {
    clearTimeout(timer);
  }
}
