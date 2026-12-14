import { BUILTIN, CAPABILITIES, configPath, loadCatalog, withProviderFile } from './ai/catalog.js';
import {
  HOTKEY_IDS, LANGS, THEMES, hotkeyOf, portOf, readStored, settingsPath, viewSettings, writeStored,
} from './settings.js';

const ID = /^[a-z][a-z0-9-]{0,31}$/;
const ENV_NAME = /^[A-Z][A-Z0-9_]{0,63}$/;
const VAULT_NAME = /^[A-Z_][A-Z0-9_]{0,63}$/;
const SECRET = new Set(['apikey', 'api_key', 'token', 'secret', 'authorization', 'password']);

export const TOOLS = ['config_read', 'config_keys', 'config_rename', 'config_set_type', 'config_set'];

export function hasSecret(value) {
  if (!value || typeof value !== 'object') return false;
  for (const [key, child] of Object.entries(value)) {
    if (SECRET.has(String(key).toLowerCase())) return true;
    if (child && typeof child === 'object' && hasSecret(child)) return true;
  }
  return false;
}

function refuse(raw) {
  if (hasSecret(raw)) return { error: 'không ghi giá trị khóa', status: 400 };
  return null;
}

function httpBase(value) {
  if (typeof value !== 'string') return null;
  let url;
  try { url = new URL(value); } catch { return null; }
  if (url.protocol !== 'http:' && url.protocol !== 'https:') return null;
  return value.replace(/\/+$/, '');
}

function modelIdOk(id) {
  return typeof id === 'string' && id === id.trim() && id.length > 0 && id.length <= 128 && !/\s/.test(id);
}

function publicProvider(provider) {
  return {
    id: provider.id,
    mode: provider.mode,
    adapter: provider.adapter,
    baseUrl: provider.baseUrl,
    ...(provider.apiKeyEnv ? { apiKeyEnv: provider.apiKeyEnv } : {}),
    ...(typeof provider.vault === 'string' ? { vault: provider.vault } : {}),
    passthrough: provider.passthrough === true,
    plugged: provider.plugged !== false,
    builtin: provider.builtin === true,
    models: (provider.models || []).map((model) => ({
      id: model.id,
      upstream: model.upstream,
      capabilities: [...(model.capabilities || [])],
    })),
  };
}

function fromStatus(provider) {
  const copy = publicProvider(provider);
  delete copy.apiKey;
  return copy;
}

function filesOf({ settingsFile, aiFile } = {}) {
  return {
    settingsFile: settingsFile || settingsPath(),
    aiFile: aiFile || configPath(),
  };
}

export async function readFull({ settingsFile, aiFile, fetchImpl = null, gatewayBody = null } = {}) {
  const files = filesOf({ settingsFile, aiFile });
  const settings = viewSettings(readStored(files.settingsFile).stored);
  let providers;
  let ignored = [];
  let gatewayLive = false;
  const body = gatewayBody || await fetchGateway(settings.gateway.port, fetchImpl);
  if (body && Array.isArray(body.providers)) {
    providers = body.providers.map(fromStatus);
    ignored = Array.isArray(body.ignored) ? body.ignored : [];
    gatewayLive = true;
  } else {
    const cat = loadCatalog(files.aiFile);
    providers = cat.providers.map(publicProvider);
    ignored = cat.ignored;
  }
  const port = settings.gateway.port;
  return {
    gateway: {
      port,
      baseUrl: `http://127.0.0.1:${port}/v1`,
    },
    mcp: {
      url: `http://127.0.0.1:${port}/mcp`,
    },
    language: settings.language,
    theme: settings.theme,
    hotkeys: settings.hotkeys,
    ai: { providers, ignored },
    gatewayLive,
  };
}

async function fetchGateway(port, fetchImpl) {
  if (typeof fetchImpl !== 'function') return null;
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), 1500);
  try {
    const res = await fetchImpl(`http://127.0.0.1:${port}/api/ai`, { signal: ctrl.signal });
    if (!res.ok) return null;
    return await res.json();
  } catch {
    return null;
  } finally {
    clearTimeout(timer);
  }
}

export function configKeys(doc) {
  const keys = [];
  const add = (path, type, extra = {}) => {
    keys.push({ path, name: path[path.length - 1], type, ...extra });
  };
  add(['gateway', 'port'], 'number');
  add(['mcp', 'url'], 'url');
  add(['language'], 'language', { enum: [...LANGS] });
  add(['theme'], 'theme', { enum: [...THEMES] });
  for (const id of HOTKEY_IDS) add(['hotkeys', id], 'hotkey');
  for (const provider of doc.ai?.providers || []) {
    const base = ['ai', 'providers', provider.id];
    add([...base, 'id'], 'providerId', { builtin: provider.builtin === true });
    add([...base, 'mode'], 'mode', { enum: ['key', 'local'] });
    add([...base, 'adapter'], 'adapter', { enum: ['openai', 'anthropic'] });
    add([...base, 'baseUrl'], 'url');
    if (provider.mode === 'key') add([...base, 'apiKeyEnv'], 'keyName');
    if (provider.mode === 'key' || typeof provider.vault === 'string') add([...base, 'vault'], 'vaultName');
    add([...base, 'plugged'], 'boolean');
    if (provider.mode === 'local') add([...base, 'passthrough'], 'boolean');
    for (const model of provider.models || []) {
      const at = [...base, 'models', model.id];
      add([...at, 'id'], 'modelId');
      add([...at, 'upstream'], 'string');
      add([...at, 'capabilities'], 'capabilities', { enum: [...CAPABILITIES] });
    }
  }
  return keys;
}

function providerOf(aiFile, id) {
  return loadCatalog(aiFile).providers.find((provider) => provider.id === id) || null;
}

function builtin(id) {
  return BUILTIN.some((provider) => provider.id === id);
}

function patchProvider(aiFile, id, change) {
  return withProviderFile(aiFile, id, (entry) => {
    const result = change(entry);
    if (result && result.error) return result;
    return { entry };
  });
}

function rewriteModels(aiFile, id, models) {
  return patchProvider(aiFile, id, (entry) => {
    entry.models = models;
    return null;
  });
}

export function configRename({ settingsFile, aiFile, path, name, ...rest }) {
  const blocked = refuse({ path, name, ...rest });
  if (blocked) return blocked;
  if (!Array.isArray(path) || typeof name !== 'string') {
    return { error: 'cần path và name', status: 400 };
  }
  const files = filesOf({ settingsFile, aiFile });
  if (path.length === 4 && path[0] === 'ai' && path[1] === 'providers' && path[3] === 'id') {
    return renameProvider(files.aiFile, path[2], name);
  }
  if (path.length === 4 && path[0] === 'ai' && path[1] === 'providers' && path[3] === 'apiKeyEnv') {
    return renameEnv(files.aiFile, path[2], name);
  }
  if (path.length === 4 && path[0] === 'ai' && path[1] === 'providers' && path[3] === 'vault') {
    return renameVault(files.aiFile, path[2], name);
  }
  if (path.length === 6 && path[0] === 'ai' && path[1] === 'providers' && path[3] === 'models' && path[5] === 'id') {
    return renameModel(files.aiFile, path[2], path[4], name);
  }
  return { error: 'không đổi tên khóa này', status: 400 };
}

function renameProvider(aiFile, id, name) {
  if (builtin(id)) return { error: 'nguồn có sẵn không đổi id', status: 400 };
  if (!ID.test(name)) return { error: 'id chỉ gồm chữ thường, số và dấu gạch, bắt đầu bằng chữ', status: 400 };
  if (!providerOf(aiFile, id)) return { error: 'không có nguồn này', status: 404 };
  return patchProvider(aiFile, id, (entry) => {
    entry.id = name;
  });
}

function renameEnv(aiFile, id, name) {
  const current = providerOf(aiFile, id);
  if (!current) return { error: 'không có nguồn này', status: 404 };
  if (current.mode !== 'key') return { error: 'nguồn local không gắn khóa', status: 400 };
  if (!ENV_NAME.test(name)) return { error: 'tên biến phải dạng TEN_BIEN', status: 400 };
  return patchProvider(aiFile, id, (entry) => {
    entry.apiKeyEnv = name;
  });
}

function renameVault(aiFile, id, name) {
  const current = providerOf(aiFile, id);
  if (!current) return { error: 'không có nguồn này', status: 404 };
  if (current.mode !== 'key') return { error: 'nguồn local không gắn khóa', status: 400 };
  if (!VAULT_NAME.test(name)) return { error: 'tên trong Két phải dạng TEN_BIEN', status: 400 };
  return patchProvider(aiFile, id, (entry) => {
    entry.vault = name;
  });
}

function renameModel(aiFile, providerId, modelId, name) {
  const current = providerOf(aiFile, providerId);
  if (!current) return { error: 'không có nguồn này', status: 404 };
  if (!modelIdOk(name)) return { error: 'id model không hợp lệ', status: 400 };
  if (!current.models.some((model) => model.id === modelId)) return { error: 'không có model này', status: 404 };
  if (current.models.some((model) => model.id === name)) return { error: 'đã có model này', status: 409 };
  const models = current.models.map((model) => (model.id === modelId ? { ...model, id: name } : { ...model }));
  return rewriteModels(aiFile, providerId, models);
}

export function configSetType({ settingsFile, aiFile, path, type, ...rest }) {
  const blocked = refuse({ path, type, ...rest });
  if (blocked) return blocked;
  if (!Array.isArray(path)) return { error: 'cần path và type', status: 400 };
  const files = filesOf({ settingsFile, aiFile });
  if (path.length === 1 && path[0] === 'language') return writeScalar(files.settingsFile, 'language', type, LANGS);
  if (path.length === 1 && path[0] === 'theme') return writeScalar(files.settingsFile, 'theme', type, THEMES);
  if (path.length === 4 && path[0] === 'ai' && path[1] === 'providers' && path[3] === 'mode') {
    return setMode(files.aiFile, path[2], type);
  }
  if (path.length === 4 && path[0] === 'ai' && path[1] === 'providers' && path[3] === 'adapter') {
    return setAdapter(files.aiFile, path[2], type);
  }
  if (path.length === 6 && path[0] === 'ai' && path[1] === 'providers' && path[3] === 'models' && path[5] === 'capabilities') {
    return setCapabilities(files.aiFile, path[2], path[4], type);
  }
  return { error: 'không đổi loại ở đường này', status: 400 };
}

function writeScalar(file, key, value, allowed) {
  if (!allowed.includes(value)) return { error: `${key} phải là ${allowed.join(' hoặc ')}`, status: 400 };
  return patchSettings(file, (stored) => {
    stored[key] = value;
    return { stored };
  });
}

function setMode(aiFile, id, mode) {
  const current = providerOf(aiFile, id);
  if (!current) return { error: 'không có nguồn này', status: 404 };
  if (mode !== 'key' && mode !== 'local') return { error: 'mode phải là key hoặc local', status: 400 };
  return patchProvider(aiFile, id, (entry) => {
    entry.mode = mode;
    if (mode === 'local') {
      delete entry.apiKeyEnv;
      return null;
    }
    if (!entry.apiKeyEnv && !current.apiKeyEnv) {
      const derived = `${id.toUpperCase().replace(/-/g, '_')}_API_KEY`;
      if (!ENV_NAME.test(derived)) return { error: 'không suy ra được tên biến khóa', status: 400 };
      entry.apiKeyEnv = derived;
    } else if (!entry.apiKeyEnv) entry.apiKeyEnv = current.apiKeyEnv;
    return null;
  });
}

function setAdapter(aiFile, id, adapter) {
  if (!providerOf(aiFile, id)) return { error: 'không có nguồn này', status: 404 };
  if (adapter !== 'openai' && adapter !== 'anthropic') {
    return { error: 'adapter phải là openai hoặc anthropic', status: 400 };
  }
  return patchProvider(aiFile, id, (entry) => {
    entry.adapter = adapter;
  });
}

function setCapabilities(aiFile, providerId, modelId, type) {
  const current = providerOf(aiFile, providerId);
  if (!current) return { error: 'không có nguồn này', status: 404 };
  if (!Array.isArray(type) || type.length === 0) return { error: 'capabilities phải là một mảng', status: 400 };
  const capabilities = [...new Set(type.filter((item) => CAPABILITIES.includes(item)))];
  if (capabilities.length !== type.length) {
    return { error: `capabilities chỉ gồm ${CAPABILITIES.join(', ')}`, status: 400 };
  }
  if (!current.models.some((model) => model.id === modelId)) return { error: 'không có model này', status: 404 };
  const models = current.models.map((model) => (
    model.id === modelId ? { ...model, capabilities } : { ...model }
  ));
  return rewriteModels(aiFile, providerId, models);
}

export function configSet({ settingsFile, aiFile, path, value, ...rest }) {
  const blocked = refuse({ path, value, ...rest });
  if (blocked) return blocked;
  if (!Array.isArray(path)) return { error: 'cần path và value', status: 400 };
  const files = filesOf({ settingsFile, aiFile });
  if (path.length === 2 && path[0] === 'gateway' && path[1] === 'port') return writePort(files.settingsFile, 'gateway', value);
  if (path.length === 1 && path[0] === 'language') return writeScalar(files.settingsFile, 'language', value, LANGS);
  if (path.length === 1 && path[0] === 'theme') return writeScalar(files.settingsFile, 'theme', value, THEMES);
  if (path.length === 2 && path[0] === 'hotkeys' && HOTKEY_IDS.includes(path[1])) {
    return writeHotkey(files.settingsFile, path[1], value);
  }
  if (path.length === 4 && path[0] === 'ai' && path[1] === 'providers' && path[3] === 'baseUrl') {
    return setBaseUrl(files.aiFile, path[2], value);
  }
  if (path.length === 4 && path[0] === 'ai' && path[1] === 'providers' && path[3] === 'plugged') {
    return setFlag(files.aiFile, path[2], 'plugged', value);
  }
  if (path.length === 4 && path[0] === 'ai' && path[1] === 'providers' && path[3] === 'passthrough') {
    return setPassthrough(files.aiFile, path[2], value);
  }
  if (path.length === 6 && path[0] === 'ai' && path[1] === 'providers' && path[3] === 'models' && path[5] === 'upstream') {
    return setUpstream(files.aiFile, path[2], path[4], value);
  }
  return { error: 'không ghi giá trị ở đường này', status: 400 };
}

function patchSettings(file, change) {
  const read = readStored(file);
  if (read.error) return { error: read.error, status: 400 };
  const result = change(read.stored);
  if (!result || result.error) return result || { error: 'không ghi được', status: 400 };
  writeStored(file, result.stored);
  return { ok: true, restartRequired: result.restartRequired || null };
}

function writePort(file, which, value) {
  const port = portOf(value);
  if (port == null) return { error: 'cổng phải là số từ 1024 đến 65535', status: 400 };
  const before = viewSettings(readStored(file).stored)[which].port;
  return patchSettings(file, (stored) => {
    stored[which] = { ...(stored[which] && typeof stored[which] === 'object' ? stored[which] : {}), port };
    return { stored, restartRequired: before === port ? null : which };
  });
}

function writeHotkey(file, id, value) {
  const hotkey = hotkeyOf(value);
  if (!hotkey) return { error: 'phím tắt cần keyCode, mods, code, label, symbol', status: 400 };
  return patchSettings(file, (stored) => {
    const hotkeys = stored.hotkeys && typeof stored.hotkeys === 'object' && !Array.isArray(stored.hotkeys)
      ? stored.hotkeys : {};
    stored.hotkeys = { ...hotkeys, [id]: hotkey };
    return { stored };
  });
}

function setBaseUrl(aiFile, id, value) {
  if (!providerOf(aiFile, id)) return { error: 'không có nguồn này', status: 404 };
  const baseUrl = httpBase(value);
  if (!baseUrl) return { error: 'baseUrl phải là http(s)', status: 400 };
  return patchProvider(aiFile, id, (entry) => {
    entry.baseUrl = baseUrl;
  });
}

function setFlag(aiFile, id, key, value) {
  if (!providerOf(aiFile, id)) return { error: 'không có nguồn này', status: 404 };
  if (typeof value !== 'boolean') return { error: `${key} phải là true hoặc false`, status: 400 };
  return patchProvider(aiFile, id, (entry) => {
    entry[key] = value;
  });
}

function setPassthrough(aiFile, id, value) {
  const current = providerOf(aiFile, id);
  if (!current) return { error: 'không có nguồn này', status: 404 };
  if (current.mode !== 'local') return { error: 'chỉ nguồn local bật passthrough', status: 400 };
  return setFlag(aiFile, id, 'passthrough', value);
}

function setUpstream(aiFile, providerId, modelId, value) {
  const current = providerOf(aiFile, providerId);
  if (!current) return { error: 'không có nguồn này', status: 404 };
  if (typeof value !== 'string' || !value.trim()) return { error: 'upstream phải là chuỗi', status: 400 };
  if (!current.models.some((model) => model.id === modelId)) return { error: 'không có model này', status: 404 };
  const upstream = value.trim();
  const models = current.models.map((model) => (
    model.id === modelId ? { ...model, upstream } : { ...model }
  ));
  return rewriteModels(aiFile, providerId, models);
}
