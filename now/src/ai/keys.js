/**
 * Khóa không ghi ra đĩa.
 * Bộ nhớ thắng biến môi trường: app vừa đẩy khóa từ Keychain là khóa đó đang được chọn.
 * Không có cả hai thì nguồn kiểu key chưa sẵn sàng — caller local vẫn gọi được nguồn local.
 *
 * Khóa trong bộ nhớ gắn với địa chỉ lúc nó được đưa vào. Nguồn đổi địa chỉ, dù qua cổng AI, MCP hay
 * sửa thẳng ai.json, thì khóa bị quên: nó không bao giờ tới một địa chỉ mà người đưa khóa chưa thấy.
 */

const KEY = /^\S+$/;

export function rememberKey(memory, provider, apiKey) {
  if (typeof apiKey !== 'string' || !KEY.test(apiKey)) {
    return { ok: false, status: 400, message: 'Khóa trống hoặc có khoảng trắng.' };
  }
  memory.set(provider.id, { apiKey, baseUrl: provider.baseUrl });
  return { ok: true };
}

export function forgetKey(memory, providerId) {
  memory.delete(providerId);
}

/** Quên khóa của nguồn đã đổi địa chỉ hoặc không còn trong danh sách. */
export function forgetMoved(memory, providers) {
  for (const [id, held] of memory) {
    if (!providers.some((p) => p.id === id && p.baseUrl === held.baseUrl)) memory.delete(id);
  }
}

export function keyState(provider, memory, env) {
  if (provider.mode !== 'key') return { ready: true, from: 'local' };
  const held = memory.get(provider.id);
  if (held && held.baseUrl !== provider.baseUrl) memory.delete(provider.id);
  else if (held) return { ready: true, from: 'memory' };
  const name = provider.apiKeyEnv;
  if (name && env[name]) return { ready: true, from: 'env' };
  return { ready: false, from: null };
}

export function keyValue(provider, memory, env) {
  const state = keyState(provider, memory, env);
  if (!state.ready || provider.mode !== 'key') return null;
  if (state.from === 'memory') return memory.get(provider.id).apiKey;
  return env[provider.apiKeyEnv];
}
