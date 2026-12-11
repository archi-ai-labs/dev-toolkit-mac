/**
 * Khóa không ghi ra đĩa.
 * Bộ nhớ thắng biến môi trường: app vừa đẩy khóa từ Keychain là khóa đó đang được chọn.
 * Không có cả hai thì nguồn kiểu key chưa sẵn sàng — caller local vẫn gọi được nguồn local.
 */

const KEY = /^\S+$/;

export function rememberKey(memory, providerId, apiKey) {
  if (typeof apiKey !== 'string' || !KEY.test(apiKey)) {
    return { ok: false, status: 400, message: 'Khóa trống hoặc có khoảng trắng.' };
  }
  memory.set(providerId, apiKey);
  return { ok: true };
}

export function forgetKey(memory, providerId) {
  memory.delete(providerId);
}

export function keyState(provider, memory, env) {
  if (provider.mode !== 'key') return { ready: true, from: 'local' };
  if (memory.has(provider.id)) return { ready: true, from: 'memory' };
  const name = provider.apiKeyEnv;
  if (name && env[name]) return { ready: true, from: 'env' };
  return { ready: false, from: null };
}

export function keyValue(provider, memory, env) {
  const state = keyState(provider, memory, env);
  if (!state.ready || provider.mode !== 'key') return null;
  if (state.from === 'memory') return memory.get(provider.id);
  return env[provider.apiKeyEnv];
}
