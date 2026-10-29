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

/** Sends a fake request through the guard and reports what it did. It comes from this machine
 *  unless `socket` says otherwise; null stands for a request that carries no socket at all. */
function send(headers: Record<string, string>, socket: { remoteAddress?: string } | null = { remoteAddress: '127.0.0.1' }) {
  const res = { statusCode: 200, end: vi.fn() };
  const next = vi.fn();
  openInEditorGuard((socket ? { headers, socket } : { headers }) as never, res as never, next);
  return { status: res.statusCode, ended: res.end.mock.calls.length > 0, passed: next.mock.calls.length > 0 };
}

const PASSED = { status: 200, ended: false, passed: true };
const REFUSED = { status: 403, ended: true, passed: false };

describe('/__open-in-editor guard', () => {
  it.each(['cross-site', 'same-site', 'none'])('refuses a request whose Sec-Fetch-Site is %s', (site) => {
    expect(send({ 'sec-fetch-site': site })).toEqual(REFUSED);
  });

  it("lets the error overlay's same-origin fetch through", () => {
    expect(send({ 'sec-fetch-site': 'same-origin' })).toEqual(PASSED);
  });

  it('lets a request with no Sec-Fetch-Site through', () => {
    expect(send({})).toEqual(PASSED);
  });

  it.each(['127.0.0.1', '::1', '::ffff:127.0.0.1'])('takes %s as this machine and still applies the header rule', (remoteAddress) => {
    expect(send({}, { remoteAddress })).toEqual(PASSED);
    expect(send({ 'sec-fetch-site': 'same-origin' }, { remoteAddress })).toEqual(PASSED);
    expect(send({ 'sec-fetch-site': 'cross-site' }, { remoteAddress })).toEqual(REFUSED);
  });

  // Under `npm run dev:lan` a peer's curl carries no Sec-Fetch-Site, so only the address stops it.
  it.each(['192.168.1.20', '10.0.0.7', 'fe80::1c2b:3aff:fe4d:5e6f', '::ffff:192.168.1.20', '127.0.0.2'])(
    'refuses a request from %s whatever its Sec-Fetch-Site',
    (remoteAddress) => {
      expect(send({}, { remoteAddress })).toEqual(REFUSED);
      expect(send({ 'sec-fetch-site': 'same-origin' }, { remoteAddress })).toEqual(REFUSED);
    },
  );

  it('refuses a request whose socket reports no address', () => {
    expect(send({}, {})).toEqual(REFUSED);
    expect(send({}, null)).toEqual(REFUSED);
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
  const pkg = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8')) as {
    scripts: Record<string, string>;
    devEngines: Record<string, unknown>;
  };
  const scripts = pkg.scripts;

  // packageManager is the min-release-age guard: npm before 11.11 does not know that setting.
  // runtime only shuts out Node lines the tooling does not support (vitest: ^24 || >=26), so the
  // preview still starts on any Node 24; 24.22.2 is recommended in the docs, not enforced here.
  it('requires npm 11.11 and Node 24 or 26+, and stops npm on either', () => {
    expect(pkg.devEngines).toEqual({
      runtime: { name: 'node', version: '^24.0.0 || >=26.0.0', onFail: 'error' },
      packageManager: { name: 'npm', version: '>=11.11.0', onFail: 'error' },
    });
  });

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
