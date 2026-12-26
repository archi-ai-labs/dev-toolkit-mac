import { PORT } from '../config.js';
import { toAnthropicBody } from './anthropic.js';
import { ANTHROPIC_VERSION, CAPABILITIES, configPath, findModel, loadCatalog, removeNode, saveNode, setPlugged, updateNode } from './catalog.js';
import { expose, readBody, sendJson } from './http.js';
import { forgetKey, forgetMoved, keyState, keyValue, rememberKey } from './keys.js';
import { claudeError, plainFetch, relay } from './relay.js';
import { renameModel } from './sse.js';

/**
 * Nguồn được im lâu nhất bao lâu; cả câu trả lời thì không giới hạn. Caller bỏ cuộc sớm hơn thì nó đóng kết nối,
 * và nguồn dừng theo. `stream`: trước byte đầu (model local lớn đang nạp) và giữa hai mẩu, bằng SDK Anthropic.
 * `whole`: câu trả lời một cục, viết xong hết mới có gì gửi về; bằng mức chờ dài nhất của SDK Anthropic.
 */
const PATIENCE_MS = { stream: 600_000, whole: 3_600_000 };
/** Bằng giới hạn của chính Claude cho một tin nhắn kèm ảnh (tài liệu: Claude API errors, 128 MB). */
const AI_BODY_LIMIT = 128 * 1024 * 1024;
const ASK = ['/v1/chat/completions', '/v1/embeddings', '/v1/messages', '/v1/messages/count_tokens'];
const isClaudePath = (pathname) => pathname === '/v1/messages' || pathname.startsWith('/v1/messages/');

export function isAiPath(pathname) {
  return pathname === '/v1'
    || pathname.startsWith('/v1/')
    || pathname === '/api/ai'
    || pathname.startsWith('/api/ai/');
}

function modelsOf(catalog, capability) {
  const data = [];
  for (const provider of catalog.providers) {
    if (provider.plugged === false) continue;
    for (const model of provider.models) {
      if (capability && !model.capabilities.includes(capability)) continue;
      data.push({
        id: model.id,
        object: 'model',
        owned_by: provider.id,
        mode: provider.mode,
        capabilities: model.capabilities,
      });
    }
  }
  return { object: 'list', data };
}

function statusOf(catalog, memory, env) {
  return {
    port: PORT,
    baseUrl: `http://127.0.0.1:${PORT}/v1`,
    providers: catalog.providers.map((provider) => {
      const state = keyState(provider, memory, env);
      return {
        id: provider.id,
        mode: provider.mode,
        adapter: provider.adapter,
        baseUrl: provider.baseUrl,
        passthrough: provider.passthrough === true,
        plugged: provider.plugged !== false,
        builtin: provider.builtin === true,
        ready: state.ready,
        keyFrom: state.from,
        apiKeyEnv: provider.apiKeyEnv || null,
        vault: typeof provider.vault === 'string' ? provider.vault : null,
        models: provider.models.map((m) => ({ id: m.id, upstream: m.upstream, capabilities: m.capabilities })),
      };
    }),
    ignored: catalog.ignored,
  };
}

/** Hỏi thật mỗi nguồn: tổng thời gian phải dưới 5 giây mà app chờ cầu nối. */
const LIVE_MS = 4000;
const LIVE_CAP = 3000;
/** Model không trò chuyện được: theo loại nguồn ghi, không ghi thì theo tên. */
function mute(id, kind) {
  if (typeof kind === 'string' && kind) return kind !== 'llm' && kind !== 'vlm';
  return /embed|rerank|bge-/i.test(id);
}

/**
 * Hỏi nguồn dồn dập dễ bị chặn vì rate limit: mỗi nguồn chỉ hỏi lần đầu, rồi tối đa 1 giờ một lần.
 * Lỗi mạng (máy LAN tắt, hết giờ) giữ 5 phút để bật máy lên là thấy; 429 cũng giữ 1 giờ.
 * Đổi địa chỉ hay kiểu cổng là nguồn mới, hỏi lại ngay. Chỉ trong bộ nhớ.
 */
export const LIVE_TTL_MS = 60 * 60_000;
const LIVE_RETRY_MS = 5 * 60_000;

/**
 * Danh sách model nguồn đang có, hỏi thẳng `/models` của nguồn (Anthropic: `/v1/models`).
 * Khóa chỉ gửi tới đúng địa chỉ của nguồn đó, như lúc chat; kết quả không bao giờ chứa khóa
 * hay chữ lỗi thô (chữ lỗi có thể lẫn header).
 */
async function liveOf(provider, ctx) {
  const t0 = Date.now();
  const base = { id: provider.id };
  const state = keyState(provider, ctx.memory, ctx.env);
  if (!state.ready) return { ...base, ok: false, reason: 'no-key' };
  const apiKey = keyValue(provider, ctx.memory, ctx.env);
  const anthropic = provider.adapter === 'anthropic';
  const url = anthropic ? `${provider.baseUrl}/v1/models?limit=1000` : `${provider.baseUrl}/models`;
  const headers = { accept: 'application/json' };
  if (anthropic) {
    if (apiKey) headers['x-api-key'] = apiKey;
    headers['anthropic-version'] = provider.apiVersion || ANTHROPIC_VERSION;
  } else if (apiKey) headers.authorization = `Bearer ${apiKey}`;
  let res;
  try {
    res = await ctx.fetchImpl(url, { headers, signal: AbortSignal.timeout(ctx.liveMs ?? LIVE_MS) });
  } catch (err) {
    const timeout = err?.name === 'TimeoutError' || err?.name === 'AbortError';
    return { ...base, ok: false, reason: timeout ? 'timeout' : 'unreachable', ms: Date.now() - t0 };
  }
  if (!res.ok) {
    res.body?.cancel?.().catch(() => {});
    return { ...base, ok: false, reason: 'http', status: res.status, ms: Date.now() - t0 };
  }
  let json;
  try { json = await res.json(); } catch { return { ...base, ok: false, reason: 'bad-reply', ms: Date.now() - t0 }; }
  const list = Array.isArray(json?.data) ? json.data : Array.isArray(json?.models) ? json.models : [];
  const idOf = (m) => (typeof m === 'string' ? m : m?.id || m?.name);
  const ids = [...new Set(list.map(idOf).filter((x) => typeof x === 'string' && x))].sort();
  /* OpenRouter kèm giá mỗi model: giá vào và ra đều 0 (hoặc tên đuôi :free) là miễn phí. */
  const zero = (v) => v !== undefined && v !== null && v !== '' && Number(v) === 0;
  const free = [...new Set(list.filter((m) => m && typeof m === 'object'
    && ((zero(m.pricing?.prompt) && zero(m.pricing?.completion)) || String(idOf(m)).endsWith(':free')))
    .map(idOf).filter((x) => typeof x === 'string' && x))].sort();
  /* Model chat: chỉ trả ra chữ. Model làm nhạc, làm ảnh (vd. lyria) trả ra thứ khác nên không tính. */
  const outs = (m) => m?.architecture?.output_modalities;
  const chat = [...new Set(list.filter((m) => Array.isArray(outs(m)) && outs(m).length === 1 && outs(m)[0] === 'text')
    .map(idOf).filter((x) => typeof x === 'string' && x))].sort();
  /* Model nhúng, xếp hạng, nghe, đọc: cổng chỉ có đường chat nên trang không mời thêm. oMLX ghi loại; Ollama chỉ có tên. */
  const silent = ids.filter((id) => mute(id, list.find((m) => idOf(m) === id)?.model_type));
  return { ...base, ok: true, ms: Date.now() - t0, total: ids.length, models: ids.slice(0, LIVE_CAP), free, chat, silent };
}

async function liveCached(provider, ctx) {
  const key = `${provider.id}|${provider.adapter}|${provider.baseUrl}`;
  const now = ctx.now();
  const hit = ctx.liveCache.get(key);
  if (hit && now < hit.until) return { ...hit.result, at: hit.at, next: hit.until };
  const pending = ctx.livePending.get(key);
  if (pending) return pending;
  const job = liveOf(provider, ctx).then((result) => {
    ctx.livePending.delete(key);
    if (result.reason === 'no-key') return result;   // chưa gửi gì đi, có khóa là hỏi ngay
    const keep = result.ok || (result.reason === 'http' && result.status === 429) ? ctx.liveTtl : LIVE_RETRY_MS;
    const entry = { at: now, until: now + keep, result };
    ctx.liveCache.set(key, entry);
    return { ...result, at: entry.at, next: entry.until };
  });
  ctx.livePending.set(key, job);
  return job;
}

async function liveAll(ctx) {
  const catalog = ctx.load();
  const plugged = catalog.providers.filter((p) => p.plugged !== false);
  return { port: PORT, providers: await Promise.all(plugged.map((p) => liveCached(p, ctx))) };
}

/**
 * `/v1/chat/completions`, `/v1/embeddings` và `/v1/messages*` của Claude: tìm nguồn của model, gắn khóa và tên model
 * của nguồn, rồi chuyển câu trả lời về ngay khi tới. Không tự thử lại: SDK của caller làm việc đó.
 */
async function ask(req, res, ctx, url) {
  const path = url.pathname;
  const native = isClaudePath(path);
  const { body, text } = await jsonText(req, ctx.bodyLimit);
  if (typeof body.model !== 'string' || !body.model) throw expose(400, 'Thiếu model.', 'bad_request');
  const found = findModel(ctx.load(), body.model);
  if (!found) throw expose(404, `Không có model "${body.model}". Xem GET /v1/models.`, 'model_not_found');
  const { provider } = found;
  const claude = provider.adapter === 'anthropic';
  if (native && !claude) {
    throw expose(400, `Model "${body.model}" thuộc nguồn ${provider.id}, không phải Claude. Gọi nó qua POST /v1/chat/completions.`, 'bad_request');
  }
  if (claude && path === '/v1/embeddings') throw expose(400, `Nguồn ${provider.id} không có embeddings.`, 'bad_request');
  const state = keyState(provider, ctx.memory, ctx.env);
  if (!state.ready) {
    throw expose(401, `Thiếu khóa cho ${provider.id}. Đặt ${provider.apiKeyEnv}, hoặc POST /api/ai/keys từ app.`, 'missing_key');
  }
  const apiKey = keyValue(provider, ctx.memory, ctx.env);
  const stream = body.stream === true;
  const to = { stream, silenceMs: ctx.patience[stream ? 'stream' : 'whole'], claude, native, fetchImpl: ctx.askImpl };
  // Chỉ những header này đi ra. Authorization hay x-api-key của caller ở lại đây.
  const headers = { 'content-type': 'application/json' };
  if (!claude) {
    if (provider.id === 'openrouter') headers['x-title'] = 'Dev Buddy';
    if (apiKey) headers.authorization = `Bearer ${apiKey}`;
    await relay(res, { ...to, url: `${provider.baseUrl}${path.slice('/v1'.length)}`, headers, body: renameModel(text, found.upstream) });
    return;
  }
  headers['x-api-key'] = apiKey ?? '';
  headers['anthropic-version'] = (native && req.headers['anthropic-version']) || provider.apiVersion || ANTHROPIC_VERSION;
  if (native) {
    if (req.headers['anthropic-beta']) headers['anthropic-beta'] = req.headers['anthropic-beta'];
    const beta = url.searchParams.get('beta') === 'true' ? '?beta=true' : ''; // `client.beta` của SDK thêm chỗ này
    await relay(res, { ...to, url: `${provider.baseUrl}${path}${beta}`, headers, body: renameModel(text, found.upstream) });
    return;
  }
  const converted = toAnthropicBody(body, found.upstream);
  if (converted.error) throw expose(400, converted.error, 'bad_request');
  const translate = { model: found.publicId, counting: body.stream_options?.include_usage === true };
  await relay(res, { ...to, url: `${provider.baseUrl}/v1/messages`, headers, body: JSON.stringify(converted.body), translate });
}

function catalogFile(ctx) {
  return typeof ctx.file === 'function' ? ctx.file() : ctx.file;
}

async function jsonText(req, limit) {
  const text = (await readBody(req, limit)).toString('utf8') || '{}';
  let body;
  try { body = JSON.parse(text); }
  catch { throw expose(400, 'Body không phải JSON.', 'bad_request'); }
  if (!body || typeof body !== 'object' || Array.isArray(body)) throw expose(400, 'Body phải là object.', 'bad_request');
  return { body, text };
}

async function jsonObject(req) {
  return (await jsonText(req)).body;
}

async function postNode(req, res, ctx) {
  const body = await jsonObject(req);
  delete body.apiKey;
  if (body.mode === 'key' && !body.apiKeyEnv && typeof body.id === 'string') {
    body.apiKeyEnv = `${body.id.toUpperCase().replace(/-/g, '_')}_API_KEY`;
  }
  const saved = saveNode(catalogFile(ctx), body);
  if (saved.error) throw expose(saved.status || 400, saved.error, 'bad_request');
  sendJson(res, 201, { ok: true, id: saved.provider.id, plugged: saved.provider.plugged !== false });
}

async function postUpdate(req, res, ctx, id) {
  const body = await jsonObject(req);
  delete body.apiKey;
  const saved = updateNode(catalogFile(ctx), id, body);
  if (saved.error) throw expose(saved.status || 400, saved.error, 'bad_request');
  forgetMoved(ctx.memory, ctx.load().providers);
  sendJson(res, 200, saved);
}

async function postPlug(req, res, ctx, id) {
  const body = await jsonObject(req);
  if (typeof body.plugged !== 'boolean') throw expose(400, 'plugged phải là true hoặc false.', 'bad_request');
  const saved = setPlugged(catalogFile(ctx), id, body.plugged);
  if (saved.error) throw expose(saved.status || 400, saved.error, 'bad_request');
  sendJson(res, 200, saved);
}

async function putKey(req, res, ctx) {
  const raw = await readBody(req);
  let body;
  try { body = JSON.parse(raw.toString('utf8') || '{}'); }
  catch { throw expose(400, 'Body không phải JSON.', 'bad_request'); }
  const id = body?.provider;
  const catalog = ctx.load();
  const provider = catalog.providers.find((p) => p.id === id);
  if (!provider) throw expose(404, 'Không có nguồn này.', 'provider_not_found');
  if (provider.mode !== 'key') throw expose(400, 'Nguồn local không nhận khóa.', 'bad_request');
  const saved = rememberKey(ctx.memory, provider, body.apiKey);
  if (!saved.ok) throw expose(saved.status, saved.message, 'bad_request');
  sendJson(res, 200, { ok: true, provider: provider.id, keyFrom: 'memory' });
}

/**
 * Cổng AI trên cùng process NOW.
 * Trả `false` khi đường không thuộc cổng này, để dashboard đi tiếp đúng handler cũ.
 * Mọi lỗi ở đây thành JSON. Một request hỏng không được làm rơi process.
 */
export function createHandler({
  load = loadCatalog,
  memory = new Map(),
  env = process.env,
  fetchImpl = undefined,
  patience = PATIENCE_MS,
  bodyLimit = AI_BODY_LIMIT,
  file = configPath,
  liveMs = LIVE_MS,
  liveTtl = LIVE_TTL_MS,
  now = Date.now,
} = {}) {
  const ctx = { load, memory, env, fetchImpl: fetchImpl ?? globalThis.fetch, askImpl: fetchImpl ?? plainFetch, patience, bodyLimit, file, liveMs, liveTtl, now, liveCache: new Map(), livePending: new Map() };

  return async function handleAi(req, res, url) {
    if (!url || !isAiPath(url.pathname)) return false;
    try {
      if (url.pathname === '/v1/models') {
        if (req.method !== 'GET') throw expose(405, 'GET.', 'method_not_allowed');
        const capability = url.searchParams.get('capability');
        if (capability && !CAPABILITIES.includes(capability)) {
          throw expose(400, `capability phải là ${CAPABILITIES.join(', ')}.`, 'bad_request');
        }
        sendJson(res, 200, modelsOf(ctx.load(), capability));
        return true;
      }
      if (ASK.includes(url.pathname)) {
        if (req.method !== 'POST') throw expose(405, 'POST.', 'method_not_allowed');
        await ask(req, res, ctx, url);
        return true;
      }
      if (url.pathname === '/api/ai') {
        if (req.method !== 'GET') throw expose(405, 'GET.', 'method_not_allowed');
        sendJson(res, 200, statusOf(ctx.load(), ctx.memory, ctx.env));
        return true;
      }
      if (url.pathname === '/api/ai/live') {
        if (req.method !== 'GET') throw expose(405, 'GET.', 'method_not_allowed');
        sendJson(res, 200, await liveAll(ctx));
        return true;
      }
      if (url.pathname === '/api/ai/nodes') {
        if (req.method !== 'POST') throw expose(405, 'POST.', 'method_not_allowed');
        await postNode(req, res, ctx);
        return true;
      }
      const plug = /^\/api\/ai\/nodes\/([^/]+)\/plug$/.exec(url.pathname);
      if (plug) {
        if (req.method !== 'POST') throw expose(405, 'POST.', 'method_not_allowed');
        await postPlug(req, res, ctx, decodeURIComponent(plug[1]));
        return true;
      }
      const nodePath = /^\/api\/ai\/nodes\/([^/]+)$/.exec(url.pathname);
      if (nodePath) {
        const id = decodeURIComponent(nodePath[1]);
        if (req.method === 'POST') {
          await postUpdate(req, res, ctx, id);
          return true;
        }
        if (req.method !== 'DELETE') throw expose(405, 'POST hoặc DELETE.', 'method_not_allowed');
        const removed = removeNode(catalogFile(ctx), id);
        if (removed.error) throw expose(removed.status || 400, removed.error, 'bad_request');
        forgetMoved(ctx.memory, ctx.load().providers);
        sendJson(res, 200, removed);
        return true;
      }
      if (url.pathname === '/api/ai/keys') {
        if (req.method !== 'POST') throw expose(405, 'POST.', 'method_not_allowed');
        await putKey(req, res, ctx);
        return true;
      }
      if (url.pathname.startsWith('/api/ai/keys/')) {
        if (req.method !== 'DELETE') throw expose(405, 'DELETE.', 'method_not_allowed');
        const id = decodeURIComponent(url.pathname.slice('/api/ai/keys/'.length));
        forgetKey(ctx.memory, id);
        sendJson(res, 200, { ok: true, provider: id });
        return true;
      }
      throw expose(404, 'Không có đường này trên cổng AI.', 'not_found');
    } catch (err) {
      if (res.headersSent || res.writableEnded) {
        res.destroy();
        return true;
      }
      const status = err.expose ? err.status || 500 : 500;
      const message = err.expose ? err.message : 'Cổng AI gặp lỗi nội bộ.';
      console.error('[now-dash] cổng AI', req.method, url.pathname, status, err.expose ? message : err.message);
      sendJson(res, status, isClaudePath(url.pathname) ? claudeError(status, message) : { error: { message, type: err.type || 'proxy_error' } });
      return true;
    }
  };
}

const processMemory = new Map();

export const handleAi = createHandler({ memory: processMemory });
