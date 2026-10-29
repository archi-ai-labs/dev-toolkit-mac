import { readFileSync } from 'node:fs';
import { describe, expect, it, vi } from 'vitest';
import config from '../vite.config.ts';
import { guardOpenInEditor, openInEditorGuard } from './devGuards.ts';

/** Plugin names in vite.config.ts order; VitePWA(...) returns an array of plugins. */
function pluginNames(): string[] {
  const names: string[] = [];
  const walk = (option: unknown): void => {
    if (Array.isArray(option)) option.forEach(walk);
    else if (typeof option === 'object' && option !== null && 'name' in option && typeof option.name === 'string')
      names.push(option.name);
  };
  walk(config.plugins);
  return names;
}

/** Sends a fake request through the guard and reports what it did. */
function send(headers: Record<string, string>) {
  const res = { statusCode: 200, end: vi.fn() };
  const next = vi.fn();
  openInEditorGuard({ headers } as never, res as never, next);
  return { status: res.statusCode, ended: res.end.mock.calls.length > 0, passed: next.mock.calls.length > 0 };
}

describe('/__open-in-editor guard', () => {
  it.each(['cross-site', 'same-site', 'none'])('refuses a request whose Sec-Fetch-Site is %s', (site) => {
    expect(send({ 'sec-fetch-site': site })).toEqual({ status: 403, ended: true, passed: false });
  });

  it("lets the error overlay's same-origin fetch through", () => {
    expect(send({ 'sec-fetch-site': 'same-origin' })).toEqual({ status: 200, ended: false, passed: true });
  });

  it('lets a request with no Sec-Fetch-Site through', () => {
    expect(send({})).toEqual({ status: 200, ended: false, passed: true });
  });

  it('is mounted on /__open-in-editor, by the dev server only', () => {
    const plugin = guardOpenInEditor();
    expect(plugin.apply).toBe('serve');
    const hook = plugin.configureServer;
    if (typeof hook !== 'function') throw new Error('configureServer is not a function');
    const use = vi.fn();
    void hook.call({} as never, { middlewares: { use } } as never);
    expect(use).toHaveBeenCalledWith('/__open-in-editor', openInEditorGuard);
  });
});

describe('vite.config.ts', () => {
  const scripts = (JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8')) as { scripts: Record<string, string> })
    .scripts;

  it('keeps dev and preview on localhost unless a :lan script asks for the network', () => {
    expect(config.server?.host).toBeUndefined();
    expect(config.preview?.host).toBeUndefined();
    expect(scripts.dev).toBe('vite');
    expect(scripts.preview).toBe('vite preview');
    expect(scripts['dev:lan']).toBe('vite --host');
    expect(scripts['preview:lan']).toBe('vite preview --host');
    expect(Object.keys(scripts).filter((name) => /--host\b/.test(scripts[name] ?? '') && !name.endsWith(':lan'))).toEqual([]);
  });

  it('lists the dev guard, and the CSP after VitePWA so the policy hashes the final HTML', () => {
    const names = pluginNames();
    expect(names).toContain('nep:guard-open-in-editor');
    expect(names).toContain('vite-plugin-pwa:build');
    expect(names.indexOf('nep:csp')).toBeGreaterThan(names.indexOf('vite-plugin-pwa:build'));
  });
});
