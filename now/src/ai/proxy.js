import { PORT } from '../config.js';
import { forwardAnthropic, toAnthropicBody } from './anthropic.js';
import { CAPABILITIES, configPath, findModel, loadCatalog, removeNode, saveNode, setPlugged, updateNode } from './catalog.js';
import { expose, readBody, sendJson } from './http.js';
import { forgetKey, keyState, keyValue, rememberKey } from './keys.js';
import { forwardOpenAI } from './openai.js';

const TIMEOUT_MS = { key: 120_000, local: 180_000 };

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

async function chat(req, res, ctx) {
  const raw = await readBody(req);
  let body;
  try { body = JSON.parse(raw.toString('utf8') || '{}'); }
  catch { throw expose(400, 'Body không phải JSON.', 'bad_request'); }
  if (!body || typeof body !== 'object' || Array.isArray(body)) throw expose(400, 'Body phải là object.', 'bad_request');
  if (typeof body.model !== 'string' || !body.model) throw expose(400, 'Thiếu model.', 'bad_request');
  const catalog = ctx.load();
  const found = findModel(catalog, body.model);
  if (!found) throw expose(404, `Không có model "${body.model}". Xem GET /v1/models.`, 'model_not_found');
  const state = keyState(found.provider, ctx.memory, ctx.env);
  if (!state.ready) {
    throw expose(401, `Thiếu khóa cho ${found.provider.id}. Đặt ${found.provider.apiKeyEnv}, hoặc POST /api/ai/keys từ app.`, 'missing_key');
  }
  const timeoutMs = ctx.timeoutMs[found.provider.mode] ?? TIMEOUT_MS.key;
  const apiKey = keyValue(found.provider, ctx.memory, ctx.env);
  if (found.provider.adapter === 'anthropic') {
    const converted = toAnthropicBody(body, found.upstream);
    if (converted.error) throw expose(400, converted.error, 'bad_request');
    await forwardAnthropic(res, {
      url: `${found.provider.baseUrl}/v1/messages`,
      body: converted.body,
      apiKey,
      apiVersion: found.provider.apiVersion || '2026-10-21',
      timeoutMs,
      publicModel: found.publicId,
      fetchImpl: ctx.fetchImpl,
    });
    return;
  }
  const extraHeaders = found.provider.id === 'openrouter' ? { 'x-title': 'Dev Tools' } : {};
  await forwardOpenAI(res, {
    url: `${found.provider.baseUrl}/chat/completions`,
    body: { ...body, model: found.upstream },
    apiKey,
    timeoutMs,
    extraHeaders,
    fetchImpl: ctx.fetchImpl,
  });
}

function catalogFile(ctx) {
  return typeof ctx.file === 'function' ? ctx.file() : ctx.file;
}

async function jsonObject(req) {
  const raw = await readBody(req);
  let body;
  try { body = JSON.parse(raw.toString('utf8') || '{}'); }
  catch { throw expose(400, 'Body không phải JSON.', 'bad_request'); }
  if (!body || typeof body !== 'object' || Array.isArray(body)) throw expose(400, 'Body phải là object.', 'bad_request');
  return body;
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
  const saved = rememberKey(ctx.memory, provider.id, body.apiKey);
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
  fetchImpl = globalThis.fetch,
  timeoutMs = TIMEOUT_MS,
  file = configPath,
} = {}) {
  const ctx = { load, memory, env, fetchImpl, timeoutMs, file };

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
      if (url.pathname === '/v1/chat/completions') {
        if (req.method !== 'POST') throw expose(405, 'POST.', 'method_not_allowed');
        await chat(req, res, ctx);
        return true;
      }
      if (url.pathname === '/api/ai') {
        if (req.method !== 'GET') throw expose(405, 'GET.', 'method_not_allowed');
        sendJson(res, 200, statusOf(ctx.load(), ctx.memory, ctx.env));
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
      sendJson(res, status, { error: { message, type: err.type || 'proxy_error' } });
      return true;
    }
  };
}

const processMemory = new Map();

export const handleAi = createHandler({ memory: processMemory });
