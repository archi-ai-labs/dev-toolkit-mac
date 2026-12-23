import { afterEach, describe, expect, it, vi } from 'vitest';
import { onRemoteRev } from './device';
import { isNative } from './env';
import { askBuddy, hostKV, inDevBuddy, installHostHooks } from './host';

type W = { webkit?: unknown; nepHost?: { rev: (r: unknown, p: unknown) => void } };
const w = globalThis as unknown as W;

/** A pretend Dev Buddy: the `nep` handler over a Map, the way Nep/NepTab.swift answers. */
function fakeApp(refuse?: string) {
  const map = new Map<string, string>();
  const postMessage = vi.fn(async (m: { op: string; key?: string; value?: string; prefix?: string }) => {
    if (refuse && m.op === 'set') return { ok: false, error: refuse };
    switch (m.op) {
      case 'get': return { ok: true, value: map.get(m.key ?? '') ?? null };
      case 'set': map.set(m.key ?? '', m.value ?? ''); return { ok: true };
      case 'del': map.delete(m.key ?? ''); return { ok: true };
      case 'keys': return { ok: true, value: [...map.keys()].filter((k) => k.startsWith(m.prefix ?? '')) };
      default: return { ok: false, error: 'unknown op' };
    }
  });
  w.webkit = { messageHandlers: { nep: { postMessage } } };
  return { map, postMessage };
}

afterEach(() => {
  delete w.webkit;
  delete w.nepHost;
});

describe('Dev Buddy host', () => {
  it('is seen only inside the app, and counts as native there', () => {
    expect(inDevBuddy()).toBe(false);
    expect(isNative()).toBe(false);
    fakeApp();
    expect(inDevBuddy()).toBe(true);
    expect(isNative()).toBe(true);
  });

  it('asks for the buddy with some words, and hears no when there is none', async () => {
    expect(await askBuddy('Thêm thói quen: ')).toBe(false);
    const { postMessage } = fakeApp();
    postMessage.mockResolvedValueOnce({ ok: true } as never);
    expect(await askBuddy('Thêm thói quen: ')).toBe(true);
    expect(postMessage).toHaveBeenLastCalledWith({ op: 'ask', value: 'Thêm thói quen: ' });
    postMessage.mockRejectedValueOnce(new Error('gone'));
    expect(await askBuddy('x')).toBe(false);
  });

  it('keeps values in the app', async () => {
    const { map } = fakeApp();
    const kv = hostKV();
    expect(kv.kind).toBe('native-file');
    expect(await kv.get('nep:data:real')).toBeUndefined();
    await kv.set('nep:data:real', '{"rev":1}');
    await kv.set('nep:draft', 'd');
    expect(map.get('nep:data:real')).toBe('{"rev":1}');
    expect(await kv.get('nep:data:real')).toBe('{"rev":1}');
    expect((await kv.keys('nep:d')).sort()).toEqual(['nep:data:real', 'nep:draft']);
    await kv.del('nep:draft');
    expect(await kv.keys('nep:draft')).toEqual([]);
  });

  it('turns a refused write into an error, so the save is tried again', async () => {
    fakeApp('STALE');
    await expect(hostKV().set('nep:data:real', '{}')).rejects.toThrow('STALE');
  });

  it('passes on a rev the app tells it, like another tab', () => {
    fakeApp();
    installHostHooks();
    const seen: [number, string][] = [];
    const stop = onRemoteRev((rev, profile) => seen.push([rev, profile]));
    w.nepHost?.rev(7, 'real');
    w.nepHost?.rev('7', 'real');
    stop();
    expect(seen).toEqual([[7, 'real']]);
  });
});
