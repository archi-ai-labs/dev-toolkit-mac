import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

import { writeAtomicSync } from '../lib/atomic.js';

/**
 * Một nguồn là một cổng upstream, thuộc đúng một trong hai kiểu:
 *   key   — cần khóa (env hoặc bộ nhớ do app đẩy vào). OpenRouter, Groq và Claude đi cửa này.
 *   local — không khóa. `local` là Ollama ở 127.0.0.1:11434, `omlx` là oMLX (cổng đọc từ cài đặt của nó).
 *
 * Adapter là cách nói chuyện, không phải nhà cung cấp: `openai` là mọi cổng
 * hiểu /chat/completions (OpenRouter, Ollama, vLLM, một hộp ảnh sau này);
 * `anthropic` là Messages API của Claude. Thêm một cổng cùng kiểu = thêm một
 * mục trong ~/.now-dashboard/ai.json, không sửa code.
 *
 * `capabilities` gắn trước trên từng model: language | image | video.
 * Chưa có model ảnh/video dựng sẵn — chưa có id upstream nào được chốt.
 * Gắn tag bằng cách khai model trong file cấu hình.
 */

export const CAPABILITIES = ['language', 'image', 'video'];

export const ID = /^[a-z][a-z0-9-]{0,31}$/;
export const ENV_NAME = /^[A-Z][A-Z0-9_]{0,63}$/;
export const VAULT_NAME = /^[A-Z_][A-Z0-9_]{0,63}$/;

/** Header `anthropic-version` khi nguồn không khai `apiVersion`. */
export const ANTHROPIC_VERSION = '2026-10-21';

export const BUILTIN = [
  {
    id: 'openrouter',
    mode: 'key',
    adapter: 'openai',
    baseUrl: 'https://openrouter.ai/api/v1',
    apiKeyEnv: 'OPENROUTER_API_KEY',
    models: [
      { id: 'openrouter/free', upstream: 'openrouter/free', capabilities: ['language'] },
    ],
  },
  {
    id: 'groq',
    mode: 'key',
    adapter: 'openai',
    baseUrl: 'https://api.groq.com/openai/v1',
    apiKeyEnv: 'GROQ_API_KEY',
    models: [
      { id: 'openai/gpt-oss-120b', upstream: 'openai/gpt-oss-120b', capabilities: ['language'] },
      { id: 'openai/gpt-oss-20b', upstream: 'openai/gpt-oss-20b', capabilities: ['language'] },
      { id: 'qwen/qwen3.8-27b', upstream: 'qwen/qwen3.8-27b', capabilities: ['language'] },
    ],
  },
  {
    id: 'claude',
    mode: 'key',
    adapter: 'anthropic',
    baseUrl: 'https://api.anthropic.com',
    apiKeyEnv: 'ANTHROPIC_API_KEY',
    apiVersion: ANTHROPIC_VERSION,
    models: [
      { id: 'claude-haiku-5-5', upstream: 'claude-haiku-5-5', capabilities: ['language'] },
    ],
  },
  {
    id: 'local',
    mode: 'local',
    adapter: 'openai',
    baseUrl: 'http://127.0.0.1:11434/v1',
    passthrough: true,
    models: [],
  },
  {
    id: 'omlx',
    mode: 'local',
    adapter: 'openai',
    baseUrl: 'http://127.0.0.1:8000/v1',
    passthrough: true,
    models: [],
  },
];

/**
 * Địa chỉ oMLX trên máy này: cổng trong cài đặt của chính nó, null khi không có thì dùng cổng mặc định ở trên.
 * File đó còn chứa khóa: chỉ lấy đúng số cổng. Địa chỉ ghi trong ai.json luôn thắng.
 */
export function omlxBase(file = process.env.OMLX_SETTINGS || path.join(os.homedir(), '.omlx', 'settings.json')) {
  try {
    const port = JSON.parse(fs.readFileSync(file, 'utf8'))?.server?.port;
    return Number.isInteger(port) && port > 0 && port < 65536 ? `http://127.0.0.1:${port}/v1` : null;
  } catch { return null; }
}

export function configPath() {
  return process.env.AI_CONFIG || path.join(os.homedir(), '.now-dashboard', 'ai.json');
}

function cloneProvider(p) {
  return {
    ...p,
    plugged: p.plugged !== false,
    builtin: true,
    models: p.models.map((m) => ({ ...m, capabilities: [...m.capabilities] })),
  };
}

export function httpBase(value) {
  if (typeof value !== 'string') return null;
  let url;
  try { url = new URL(value); } catch { return null; }
  if (url.protocol !== 'http:' && url.protocol !== 'https:') return null;
  return value.replace(/\/+$/, '');
}

function capabilitiesOf(raw) {
  if (!Array.isArray(raw) || raw.length === 0) return ['language'];
  const caps = [...new Set(raw.filter((c) => CAPABILITIES.includes(c)))];
  return caps.length ? caps : null;
}

function modelOf(raw) {
  if (!raw || typeof raw.id !== 'string' || !raw.id.trim()) return null;
  const capabilities = capabilitiesOf(raw.capabilities);
  if (!capabilities) return null;
  const id = raw.id.trim();
  const upstream = typeof raw.upstream === 'string' && raw.upstream.trim() ? raw.upstream.trim() : id;
  return { id, upstream, capabilities };
}

function freshProvider(raw) {
  if (!raw || typeof raw !== 'object') return { error: 'mục không phải object' };
  if (!ID.test(raw.id || '')) return { error: 'id chỉ gồm chữ thường, số và dấu gạch, bắt đầu bằng chữ' };
  if (raw.mode !== 'key' && raw.mode !== 'local') return { error: 'mode phải là key hoặc local' };
  if (raw.adapter !== 'openai' && raw.adapter !== 'anthropic') return { error: 'adapter phải là openai hoặc anthropic' };
  const baseUrl = httpBase(raw.baseUrl);
  if (!baseUrl) return { error: 'baseUrl phải là http(s)' };
  if (raw.mode === 'key' && !ENV_NAME.test(raw.apiKeyEnv || '')) {
    return { error: 'nguồn key cần apiKeyEnv dạng TEN_BIEN' };
  }
  if (raw.mode === 'local' && raw.apiKeyEnv) return { error: 'nguồn local không khai apiKeyEnv' };
  if (raw.vault !== undefined && raw.vault !== '' && (typeof raw.vault !== 'string' || !VAULT_NAME.test(raw.vault))) {
    return { error: 'tên trong Két phải dạng TEN_BIEN' };
  }
  if (!Array.isArray(raw.models)) return { error: 'models phải là một mảng' };
  const models = [];
  for (const item of raw.models) {
    const model = modelOf(item);
    if (!model) return { error: `model không hợp lệ trong ${raw.id}` };
    models.push(model);
  }
  return {
    provider: {
      id: raw.id,
      mode: raw.mode,
      adapter: raw.adapter,
      baseUrl,
      ...(raw.mode === 'key' ? { apiKeyEnv: raw.apiKeyEnv } : {}),
      ...(raw.mode === 'key' && typeof raw.vault === 'string' && raw.vault !== '' ? { vault: raw.vault } : {}),
      ...(typeof raw.apiVersion === 'string' ? { apiVersion: raw.apiVersion } : {}),
      ...(raw.passthrough === true ? { passthrough: true } : {}),
      plugged: raw.plugged !== false,
      builtin: false,
      models,
    },
  };
}

/**
 * Ghi đè mode, adapter và tên biến khóa của một nguồn đã có, kể cả nguồn gắn sẵn.
 * Mục không hợp lệ bị bỏ qua, nguồn giữ giá trị cũ.
 */
function applyOverride(existing, raw, ignored) {
  const id = existing.id;
  const wantsMode = raw.mode !== undefined;
  const wantsEnv = raw.apiKeyEnv !== undefined;
  if (wantsMode || wantsEnv) {
    const mode = wantsMode ? raw.mode : existing.mode;
    if (mode !== 'key' && mode !== 'local') {
      ignored.push({ id, reason: 'mode phải là key hoặc local' });
    } else if (mode === 'local') {
      if (wantsEnv && raw.apiKeyEnv) ignored.push({ id, reason: 'nguồn local không khai apiKeyEnv' });
      else {
        existing.mode = 'local';
        delete existing.apiKeyEnv;
      }
    } else {
      const env = wantsEnv ? raw.apiKeyEnv : existing.apiKeyEnv;
      if (typeof env !== 'string' || !ENV_NAME.test(env)) {
        ignored.push({ id, reason: 'nguồn key cần apiKeyEnv dạng TEN_BIEN' });
      } else {
        existing.mode = 'key';
        existing.apiKeyEnv = env;
      }
    }
  }
  if (raw.adapter !== undefined) {
    if (raw.adapter !== 'openai' && raw.adapter !== 'anthropic') {
      ignored.push({ id, reason: 'adapter phải là openai hoặc anthropic' });
    } else existing.adapter = raw.adapter;
  }
}

/** Mảng `models` trong file là cả danh sách, không phải phần thêm. Nguồn key không được rỗng. */
function replaceModels(existing, incoming) {
  const models = [];
  for (const item of incoming) {
    const model = modelOf(item);
    if (!model) return { error: `model không hợp lệ khi ghi đè ${existing.id}` };
    models.push(model);
  }
  if (existing.mode === 'key' && models.length === 0) {
    return { error: 'nguồn dùng khóa cần ít nhất một model' };
  }
  if (existing.mode === 'local') existing.passthrough = models.length === 0;
  return { models };
}

/** Ghép file người dùng lên các nguồn có sẵn. Mục hỏng bị bỏ, không làm rơi cả cổng. */
export function mergeCatalog(doc, omlx = null) {
  const providers = BUILTIN.map(cloneProvider);
  if (omlx) providers.find((p) => p.id === 'omlx').baseUrl = omlx;
  const ignored = [];
  const list = doc && Array.isArray(doc.providers) ? doc.providers : [];
  for (const raw of list) {
    const id = raw && typeof raw.id === 'string' ? raw.id : null;
    const existing = id ? providers.find((p) => p.id === id) : null;
    if (existing) {
      applyOverride(existing, raw, ignored);
      if (raw.baseUrl !== undefined) {
        const baseUrl = httpBase(raw.baseUrl);
        if (!baseUrl) ignored.push({ id, reason: 'baseUrl ghi đè không phải http(s) — giữ địa chỉ cũ' });
        else existing.baseUrl = baseUrl;
      }
      if (raw.models !== undefined) {
        if (!Array.isArray(raw.models)) ignored.push({ id, reason: 'models ghi đè phải là mảng' });
        else {
          const replaced = replaceModels(existing, raw.models);
          if (replaced.error) ignored.push({ id, reason: replaced.error });
          else existing.models = replaced.models;
        }
      }
      if (raw.passthrough === true) existing.passthrough = true;
      else if (raw.passthrough === false) existing.passthrough = false;
      if (raw.plugged === false) existing.plugged = false;
      else if (raw.plugged === true) existing.plugged = true;
      if (raw.vault !== undefined) {
        if (raw.vault === '') existing.vault = '';
        else if (typeof raw.vault === 'string' && VAULT_NAME.test(raw.vault)) existing.vault = raw.vault;
        else ignored.push({ id, reason: 'tên trong Két phải dạng TEN_BIEN' });
      }
      continue;
    }
    const built = freshProvider(raw);
    if (built.error) {
      ignored.push({ id, reason: built.error });
      continue;
    }
    providers.push(built.provider);
  }
  return { providers, ignored };
}

export function loadCatalog(file = configPath()) {
  const omlx = omlxBase();
  if (!file || !fs.existsSync(file)) return mergeCatalog(null, omlx);
  try {
    return mergeCatalog(JSON.parse(fs.readFileSync(file, 'utf8')), omlx);
  } catch (err) {
    const cat = mergeCatalog(null, omlx);
    cat.ignored.push({ id: null, reason: `không đọc được file cấu hình: ${err.message}` });
    return cat;
  }
}

/**
 * Id khớp nguyên văn thắng trước. Sau đó mới tới lối tắt `local/<tên>`
 * (và mọi nguồn local bật passthrough): phần sau dấu gạch là tên model phía upstream.
 * `openrouter/free` khớp nguyên văn nguồn OpenRouter, không bị hiểu nhầm là lối tắt.
 * `openai/gpt-oss-120b` và `qwen/qwen3.8-27b` cũng khớp nguyên văn nguồn Groq.
 */
export function findModel(catalog, modelId) {
  if (typeof modelId !== 'string' || !modelId) return null;
  for (const provider of catalog.providers) {
    if (provider.plugged === false) continue;
    const listed = provider.models.find((m) => m.id === modelId);
    if (listed) {
      return {
        provider,
        publicId: listed.id,
        upstream: listed.upstream,
        capabilities: listed.capabilities,
      };
    }
  }
  const slash = modelId.indexOf('/');
  if (slash <= 0) return null;
  const provider = catalog.providers.find((p) => p.plugged !== false && p.id === modelId.slice(0, slash) && p.passthrough && p.mode === 'local');
  if (!provider) return null;
  const upstream = modelId.slice(slash + 1);
  if (!upstream) return null;
  return { provider, publicId: modelId, upstream, capabilities: ['language'] };
}

function readDoc(file) {
  if (!file || !fs.existsSync(file)) return { doc: { providers: [] } };
  let parsed;
  try { parsed = JSON.parse(fs.readFileSync(file, 'utf8')); }
  catch (err) { return { error: `không đọc được file cấu hình: ${err.message}`, status: 400 }; }
  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
    return { error: 'file cấu hình không phải object', status: 400 };
  }
  if (!Array.isArray(parsed.providers)) parsed.providers = [];
  return { doc: parsed };
}

function writeDoc(file, doc) {
  writeAtomicSync(file, `${JSON.stringify(doc, null, 2)}\n`);
}

function stripSecrets(entry) {
  for (const key of ['apiKey', 'token', 'secret', 'authorization', 'password']) delete entry[key];
}

/**
 * Sửa mục trong file cấu hình. Nguồn gắn sẵn chưa có dòng thì tạo một dòng `{ id }`.
 * `change` trả `{ error, status }` để hủy, hoặc `{ entry }` để ghi mục đó.
 */
export function withProviderFile(file, id, change) {
  if (!ID.test(id || '')) return { error: 'không có nguồn này', status: 404 };
  const read = readDoc(file);
  if (read.error) return read;
  const builtin = BUILTIN.some((p) => p.id === id);
  let index = read.doc.providers.findIndex((p) => p && p.id === id);
  if (index < 0) {
    if (!builtin && !loadCatalog(file).providers.some((p) => p.id === id)) {
      return { error: 'không có nguồn này', status: 404 };
    }
    read.doc.providers.push({ id });
    index = read.doc.providers.length - 1;
  }
  const result = change(read.doc.providers[index]);
  if (!result || result.error) return result || { error: 'không sửa được', status: 400 };
  const stored = result.entry;
  if (!stored || typeof stored !== 'object') return { error: 'không sửa được', status: 400 };
  stripSecrets(stored);
  if (stored.id !== id) {
    if (builtin) return { error: 'nguồn có sẵn không đổi id', status: 400 };
    if (!ID.test(stored.id || '')) return { error: 'id chỉ gồm chữ thường, số và dấu gạch, bắt đầu bằng chữ', status: 400 };
    if (BUILTIN.some((p) => p.id === stored.id)) return { error: 'trùng id nguồn có sẵn', status: 409 };
    if (read.doc.providers.some((p, i) => i !== index && p && p.id === stored.id)) {
      return { error: 'đã có nguồn này', status: 409 };
    }
  }
  read.doc.providers[index] = stored;
  writeDoc(file, read.doc);
  return { ok: true, id: stored.id };
}

function storedProvider(p) {
  return {
    id: p.id,
    mode: p.mode,
    adapter: p.adapter,
    baseUrl: p.baseUrl,
    ...(p.apiKeyEnv ? { apiKeyEnv: p.apiKeyEnv } : {}),
    ...(typeof p.vault === 'string' ? { vault: p.vault } : {}),
    ...(p.apiVersion ? { apiVersion: p.apiVersion } : {}),
    ...(p.passthrough ? { passthrough: true } : {}),
    ...(p.plugged === false ? { plugged: false } : {}),
    models: p.models,
  };
}

/** Thêm một node mới vào file. Không ghi khóa. Không đè nguồn có sẵn. */
export function saveNode(file, raw) {
  const body = raw && typeof raw === 'object' ? { ...raw } : null;
  if (!body) return { error: 'mục không phải object', status: 400 };
  delete body.apiKey;
  if (body.mode === 'key' && (!Array.isArray(body.models) || body.models.length === 0)) {
    return { error: 'nguồn dùng khóa cần ít nhất một model', status: 400 };
  }
  if (body.mode === 'local' && (!Array.isArray(body.models) || body.models.length === 0)) {
    body.models = [];
    body.passthrough = true;
  }
  if (BUILTIN.some((p) => p.id === body.id)) {
    return { error: 'nguồn có sẵn chỉ cắm hoặc gỡ, không tạo lại', status: 409 };
  }
  const built = freshProvider(body);
  if (built.error) return { error: built.error, status: 400 };
  const read = readDoc(file);
  if (read.error) return read;
  if (read.doc.providers.some((p) => p && p.id === built.provider.id)) {
    return { error: 'đã có node này', status: 409 };
  }
  read.doc.providers.push(storedProvider(built.provider));
  writeDoc(file, read.doc);
  return { provider: built.provider };
}

/** Mục của nguồn này trong file. Nguồn gắn sẵn chưa từng bị sửa thì chưa có mục: tạo mới. */
function entryOf(doc, id) {
  let entry = doc.providers.find((p) => p && p.id === id);
  if (!entry) {
    entry = { id };
    doc.providers.push(entry);
  }
  return entry;
}

/** Cắm hoặc gỡ một node đang có. Gỡ thì caller không gọi được, node vẫn còn để cắm lại. */
export function setPlugged(file, id, plugged) {
  if (!ID.test(id || '')) return { error: 'không có node này', status: 404 };
  const cat = loadCatalog(file);
  if (!cat.providers.some((p) => p.id === id)) return { error: 'không có node này', status: 404 };
  const read = readDoc(file);
  if (read.error) return read;
  const entry = entryOf(read.doc, id);
  entry.plugged = plugged === true;
  writeDoc(file, read.doc);
  return { ok: true, id, plugged: entry.plugged };
}

/**
 * Sửa địa chỉ hoặc model của một node đang có. Không ghi khóa.
 * Mảng `models` gửi lên thay cả danh sách của nguồn đó, kể cả model gắn sẵn.
 */
export function updateNode(file, id, raw) {
  if (!ID.test(id || '')) return { error: 'không có node này', status: 404 };
  const body = raw && typeof raw === 'object' ? { ...raw } : null;
  if (!body) return { error: 'mục không phải object', status: 400 };
  delete body.apiKey;
  const current = loadCatalog(file).providers.find((p) => p.id === id);
  if (!current) return { error: 'không có node này', status: 404 };
  const read = readDoc(file);
  if (read.error) return read;
  const entry = entryOf(read.doc, id);
  if (body.baseUrl !== undefined) {
    const baseUrl = httpBase(body.baseUrl);
    if (!baseUrl) return { error: 'baseUrl phải là http(s)', status: 400 };
    entry.baseUrl = baseUrl;
  }
  if (body.vault !== undefined) {
    if (current.mode !== 'key') return { error: 'nguồn local không gắn khóa', status: 400 };
    if (body.vault !== '' && (typeof body.vault !== 'string' || !VAULT_NAME.test(body.vault))) {
      return { error: 'tên trong Két phải dạng TEN_BIEN', status: 400 };
    }
    entry.vault = body.vault;
  }
  if (body.models !== undefined) {
    if (!Array.isArray(body.models)) return { error: 'models phải là một mảng', status: 400 };
    if (current.mode === 'key' && body.models.length === 0) {
      return { error: 'nguồn dùng khóa cần ít nhất một model', status: 400 };
    }
    const models = [];
    for (const item of body.models) {
      const model = modelOf(item);
      if (!model) return { error: 'model không hợp lệ', status: 400 };
      models.push(model);
    }
    entry.models = models;
    if (current.mode === 'local') entry.passthrough = models.length === 0;
  }
  writeDoc(file, read.doc);
  return { ok: true, id };
}

/** Xoá node người dùng thêm. Nguồn có sẵn chỉ gỡ được. */
export function removeNode(file, id) {
  if (!ID.test(id || '')) return { error: 'không có node này', status: 404 };
  if (BUILTIN.some((p) => p.id === id)) {
    return { error: 'nguồn có sẵn không xoá được, chỉ gỡ khỏi cổng', status: 400 };
  }
  const read = readDoc(file);
  if (read.error) return read;
  const before = read.doc.providers.length;
  read.doc.providers = read.doc.providers.filter((p) => !p || p.id !== id);
  if (read.doc.providers.length === before) return { error: 'không có node này', status: 404 };
  writeDoc(file, read.doc);
  return { ok: true, id };
}
