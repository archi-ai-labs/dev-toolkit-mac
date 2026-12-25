import { pullSse } from './sse.js';

/**
 * OpenAI chat ↔ Messages API của Claude, cho caller gọi `/v1/chat/completions` với model Claude.
 * Thứ Claude không có thì từ chối và nêu tên, không bao giờ nuốt im; chỉ bỏ qua trường không đổi được
 * câu trả lời (HARMLESS). Ai cần đủ tính năng của Claude thì gọi `/v1/messages`.
 * Bản Rust là server/src/claude.rs. Sửa một bên thì sửa cả hai.
 */

/** Gợi ý và sổ sách riêng của caller: thiếu chúng thì câu trả lời vẫn đúng thứ đã hỏi. */
const HARMLESS = new Set(['user', 'metadata', 'store', 'service_tier', 'seed', 'prediction', 'safety_identifier',
  'prompt_cache_key', 'prompt_cache_retention', 'verbosity']);
const TRANSLATED = new Set(['model', 'messages', 'max_tokens', 'max_completion_tokens', 'stream', 'stream_options',
  'response_format', 'tools', 'tool_choice', 'parallel_tool_calls', 'stop', 'reasoning_effort']);

/** Mảng không phải số, dù Number([1]) là 1. */
const num = (v) => (typeof v === 'object' ? NaN : Number(v));

/** Trường Claude không có, chỉ cho qua ở giá trị nghĩa là "như thường". */
const USUAL = {
  n: (v) => num(v) === 1,
  temperature: (v) => num(v) === 1,
  top_p: (v) => num(v) === 1,
  presence_penalty: (v) => num(v) === 0,
  frequency_penalty: (v) => num(v) === 0,
  top_logprobs: (v) => num(v) === 0,
  logprobs: (v) => v === false,
  logit_bias: (v) => isObj(v) && !Object.keys(v).length,
  modalities: (v) => Array.isArray(v) && v.length === 1 && v[0] === 'text',
};

class Refused extends Error {}
const refuse = (message) => { throw new Refused(message); };
const isObj = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
const word = (v) => (typeof v === 'string' && v ? v : null);

// ── Request ──

const blocksOf = (content) => (typeof content === 'string' ? (content ? [{ type: 'text', text: content }] : []) : content);

function imageBlock(part) {
  const url = word(part.image_url) || word(part.image_url?.url);
  if (!url) refuse('image_url thiếu địa chỉ. Claude nhận chữ và ảnh.');
  if (url.startsWith('data:')) {
    const cut = url.indexOf(';base64,');
    if (cut < 0) refuse('Ảnh dạng data: phải là base64.');
    return { type: 'image', source: { type: 'base64', media_type: url.slice(5, cut).split(';')[0], data: url.slice(cut + 8) } };
  }
  if (!/^https?:\/\//.test(url)) refuse('Địa chỉ ảnh phải là http(s) hoặc data:.');
  return { type: 'image', source: { type: 'url', url } };
}

/** Chữ khi chỉ có chữ, còn lại là mảng block của Claude. */
function contentOf(content, images) {
  if (typeof content === 'string') return content;
  if (!Array.isArray(content)) refuse('content không đọc được');
  let text = '';
  const blocks = [];
  for (const part of content) {
    if (typeof part === 'string') text += part;
    else if (part?.type === 'text' && typeof part.text === 'string') text += part.text;
    else if (part?.type === 'refusal' && typeof part.refusal === 'string') text += part.refusal;
    else if (images && part?.type === 'image_url') {
      blocks.push(...blocksOf(text), imageBlock(part));
      text = '';
    } else {
      refuse(`Nội dung kiểu "${part?.type ?? '?'}" không dùng được ở đây với Claude, chỉ nhận ${images ? 'chữ và ảnh' : 'chữ'}.`);
    }
  }
  return blocks.length ? [...blocks, ...blocksOf(text)] : text;
}

function assistantContent(message) {
  if (message.function_call != null) refuse('function_call là dạng cũ. Dùng tool_calls.');
  const calls = message.tool_calls ?? [];
  if (!Array.isArray(calls)) refuse('tool_calls phải là một mảng.');
  if (!calls.length) return contentOf(message.content, false);
  const blocks = message.content == null ? [] : blocksOf(contentOf(message.content, false));
  for (const call of calls) {
    const id = word(call?.id);
    const name = word(call?.function?.name);
    if (!id || !name) refuse('tool_calls thiếu id hoặc function.name.');
    const args = typeof call.function.arguments === 'string' ? call.function.arguments : '';
    let input = null;
    try { input = args.trim() ? JSON.parse(args) : {}; } catch { /* báo ở dưới */ }
    if (!isObj(input)) refuse(`arguments của tool "${name}" không phải object JSON.`);
    blocks.push({ type: 'tool_use', id, name, input });
  }
  return blocks;
}

function toolResult(message) {
  const id = word(message.tool_call_id);
  if (!id) refuse('Tin nhắn role "tool" thiếu tool_call_id.');
  const content = contentOf(message.content, true);
  return [{ type: 'tool_result', tool_use_id: id, ...(content.length ? { content } : {}) }];
}

function toolsOf(list) {
  if (!Array.isArray(list)) refuse('tools phải là một mảng.');
  return list.map((tool) => {
    if (tool?.type !== 'function') refuse(`Tool kiểu "${tool?.type ?? '?'}" không dùng được với Claude ở đường này, chỉ nhận "function".`);
    const f = tool.function;
    if (!word(f?.name)) refuse('Tool thiếu function.name.');
    const empty = f.parameters == null || (isObj(f.parameters) && !Object.keys(f.parameters).length);
    return {
      name: f.name,
      ...(f.description != null ? { description: f.description } : {}),
      input_schema: empty ? { type: 'object', properties: {} } : f.parameters,
      ...(f.strict === true ? { strict: true } : {}),
    };
  });
}

function toolChoice(openai, hasTools) {
  const asked = openai.tool_choice ?? null;
  let choice = null;
  if (asked === 'auto' || asked === 'none') choice = { type: asked };
  else if (asked === 'required') choice = { type: 'any' };
  else if (asked !== null) {
    const name = asked.type === 'function' ? word(asked.function?.name) : null;
    if (!name) refuse('tool_choice phải là auto, none, required hoặc một function.');
    choice = { type: 'tool', name };
  }
  if (!hasTools) {
    if (choice?.type === 'any' || choice?.type === 'tool') refuse('tool_choice bắt gọi tool nhưng không có tools.');
    return null;
  }
  if (openai.parallel_tool_calls === false && choice?.type !== 'none') {
    choice = { ...(choice || { type: 'auto' }), disable_parallel_tool_use: true };
  }
  return choice;
}

function translate(openai, upstreamModel) {
  if (!Array.isArray(openai.messages)) refuse('Thiếu messages.');
  for (const [key, value] of Object.entries(openai)) {
    if (value === null || TRANSLATED.has(key) || HARMLESS.has(key)) continue;
    if (Object.hasOwn(USUAL, key) && USUAL[key](value)) continue;
    refuse(`Claude không nhận "${key}" ở đường này. Bỏ trường đó, hoặc gọi POST /v1/messages.`);
  }
  const system = [];
  const out = [];
  for (const message of openai.messages) {
    let role = message?.role;
    let content;
    if (role === 'system' || role === 'developer') {
      const text = contentOf(message.content, false);
      if (text) system.push(text);
      continue;
    }
    if (role === 'user') content = contentOf(message.content, true);
    else if (role === 'assistant') content = assistantContent(message);
    else if (role === 'tool') {
      role = 'user';
      content = toolResult(message);
    } else refuse(`Role "${role}" không dùng được với Claude.`);
    if (!content.length) continue;
    // Claude muốn hai bên lần lượt: hai tin liền nhau của một bên gộp làm một.
    const prev = out[out.length - 1];
    if (prev?.role !== role) out.push({ role, content });
    else if (typeof prev.content === 'string' && typeof content === 'string') prev.content += `\n${content}`;
    else prev.content = [...blocksOf(prev.content), ...blocksOf(content)];
  }
  if (out[0]?.role !== 'user') refuse('Claude cần tin nhắn đầu là user.');
  const limit = [openai.max_completion_tokens, openai.max_tokens].map(num).find((n) => n > 0);
  const body = { model: upstreamModel, max_tokens: limit || 4000, messages: out };
  if (system.length) body.system = system.join('\n\n');
  if (openai.stream === true) body.stream = true;

  const stop = openai.stop ?? [];
  const stops = typeof stop === 'string' ? [stop] : stop;
  if (!Array.isArray(stops) || stops.some((s) => typeof s !== 'string')) refuse('stop phải là chữ hoặc mảng chữ.');
  if (stops.length) body.stop_sequences = stops;

  const tools = openai.tools == null ? [] : toolsOf(openai.tools);
  const choice = toolChoice(openai, tools.length > 0);
  if (tools.length) body.tools = tools;
  if (choice) body.tool_choice = choice;

  const output = {};
  const effort = openai.reasoning_effort ?? null;
  // Không phải model Claude nào cũng tắt được phần suy nghĩ; mức thấp nhất thì model nào cũng nhận.
  if (effort === 'none' || effort === 'minimal') output.effort = 'low';
  else if (['low', 'medium', 'high', 'xhigh', 'max'].includes(effort)) output.effort = effort;
  else if (effort !== null) refuse('reasoning_effort phải là none, minimal, low, medium, high, xhigh hoặc max.');
  const format = openai.response_format ?? null;
  if (format?.type === 'json_schema') {
    const schema = format.json_schema?.schema;
    if (!isObj(schema)) refuse('response_format thiếu json_schema.schema.');
    output.format = { type: 'json_schema', schema };
  } else if (format !== null && format.type !== 'text') refuse('Claude chỉ nhận response_format kiểu json_schema hoặc text.');
  if (Object.keys(output).length) body.output_config = output;
  return body;
}

/** OpenAI chat → body Messages API: `{ body }`, hoặc `{ error }` nói rõ thứ không dịch được. */
export function toAnthropicBody(openai, upstreamModel) {
  try {
    return { body: translate(openai, upstreamModel) };
  } catch (err) {
    if (err instanceof Refused) return { error: err.message };
    throw err;
  }
}

// ── Trả lời ──

const FINISH = { end_turn: 'stop', stop_sequence: 'stop', max_tokens: 'length', tool_use: 'tool_calls', refusal: 'content_filter' };
/** Không phải câu trả lời đã hỏi: không được ghi "stop", kẻo bị coi là trọn. */
const SHORT = new Set(['model_context_window_exceeded', 'schema_enforcement_failed', 'server_timeout', 'pause_turn']);

/** Lý do dừng theo từ của OpenAI, kèm đúng từ của Claude khi OpenAI không có từ tương đương. */
function finished(stopReason) {
  if (!stopReason) return { finish_reason: 'stop' };
  if (Object.hasOwn(FINISH, stopReason)) return { finish_reason: FINISH[stopReason] };
  return { finish_reason: SHORT.has(stopReason) ? 'length' : 'stop', native_finish_reason: stopReason };
}

export function fromAnthropic(json, publicModel) {
  const blocks = Array.isArray(json.content) ? json.content : [];
  const text = blocks.filter((b) => b?.type === 'text').map((b) => b.text || '').join('');
  const calls = blocks.filter((b) => b?.type === 'tool_use' && b.name)
    .map((b) => ({ id: b.id, type: 'function', function: { name: b.name, arguments: JSON.stringify(b.input ?? {}) } }));
  const message = { role: 'assistant', content: !text && calls.length ? null : text, ...(calls.length ? { tool_calls: calls } : {}) };
  return {
    id: json.id || 'chatcmpl-local',
    object: 'chat.completion',
    model: publicModel,
    choices: [{ index: 0, message, ...finished(json.stop_reason) }],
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

/** Stream của Claude đổi sang stream OpenAI, đến đâu đổi đến đó. Mỗi hàm trả phần chữ cần gửi tiếp. */
export class ClaudeStream {
  constructor(model, counting) {
    this.model = model;
    this.counting = counting;
    this.usage = null;
    this.stopReason = null;
    this.calls = [];
    this.ended = false; // đã gửi phần kết, hoặc một lỗi thay cho nó: không gì được theo sau
    this.pending = '';
    this.decoder = new TextDecoder();
  }

  feed(bytes) {
    return this.#take(this.decoder.decode(bytes, { stream: true }));
  }

  /** Nguồn đã đóng. Chưa thấy phần kết của Claude thì câu trả lời bị cắt, và caller được báo. */
  close() {
    return this.#take('\n\n') + this.fail('Claude ngắt giữa chừng, câu trả lời chưa trọn.', 'upstream_cut');
  }

  /** Lỗi giữa stream, đúng dạng SDK OpenAI ném ra. Không có `[DONE]` theo sau. */
  fail(message, type, code) {
    if (this.ended) return '';
    this.ended = true;
    return this.#line([{ index: 0, delta: { content: '' }, finish_reason: 'error' }], { error: { message, type, ...(code ? { code } : {}) } });
  }

  #take(text) {
    const pulled = pullSse(this.pending + text);
    this.pending = pulled.rest;
    return pulled.events.map((e) => this.event(e)).join('');
  }

  event({ event, data }) {
    let json;
    try { json = JSON.parse(data); } catch { return ''; }
    if (this.ended) return '';
    switch (json.type ?? event) {
      case 'ping': return ': ping\n\n'; // caller thấy đường còn sống trong lúc Claude nghĩ lâu
      case 'message_start':
      case 'message_delta': {
        const usage = json.message ? json.message.usage : json.usage;
        if (this.counting && usage) this.usage = { ...this.usage, ...usage }; // số cộng dồn: sau đè trước
        this.stopReason = json.delta?.stop_reason ?? this.stopReason;
        return '';
      }
      case 'content_block_start': {
        const b = json.content_block;
        if (b?.type !== 'tool_use') return '';
        this.calls.push({ block: json.index, input: b.input ?? {}, begun: false });
        return this.#delta({ tool_calls: [{ index: this.calls.length - 1, id: b.id, type: 'function', function: { name: b.name, arguments: '' } }] });
      }
      case 'content_block_delta':
        if (json.delta?.type === 'text_delta' && json.delta.text) return this.#delta({ content: json.delta.text });
        if (json.delta?.type === 'input_json_delta' && json.delta.partial_json) return this.#arguments(json.index, json.delta.partial_json);
        return '';
      case 'content_block_stop': return this.#arguments(json.index, null);
      case 'message_stop': {
        this.ended = true;
        return (this.stopReason ? this.#line([{ index: 0, delta: {}, ...finished(this.stopReason) }]) : '')
          + (this.usage ? this.#line([], { usage: openaiUsage(this.usage) }) : '')
          + 'data: [DONE]\n\n';
      }
      case 'error': return this.fail(json.error?.message || 'Claude báo lỗi giữa chừng.', 'upstream_error', json.error?.type);
      default: return '';
    }
  }

  /** Thêm một mẩu arguments. `null`: block đã xong; tool không có tham số thì lúc này mới nhận `{}`. */
  #arguments(block, more) {
    const index = this.calls.findLastIndex((c) => c.block === block);
    if (index < 0 || (more === null && this.calls[index].begun)) return '';
    this.calls[index].begun = true;
    return this.#delta({ tool_calls: [{ index, function: { arguments: more ?? JSON.stringify(this.calls[index].input) } }] });
  }

  #delta(delta) {
    return this.#line([{ index: 0, delta, finish_reason: null }]);
  }

  #line(choices, extra = {}) {
    return `data: ${JSON.stringify({ id: 'chatcmpl-local', object: 'chat.completion.chunk', model: this.model, choices, ...extra })}\n\n`;
  }
}
