import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { JSDOM } from 'jsdom';
import { describe, expect, it } from 'vitest';
import { cspFor, cspPlugin, inlineScriptHashes, withCsp } from './csp.ts';

const indexHtml = readFileSync(new URL('../index.html', import.meta.url), 'utf8');

/**
 * What a browser allows: the sha256 of each inline script's text as a real HTML parser produced
 * it, not as the plugin's regex sees it.
 */
function browserHashes(html: string): string[] {
  const scripts = [...new JSDOM(html).window.document.querySelectorAll('script:not([src])')];
  return scripts.map((s) => `'sha256-${createHash('sha256').update(s.textContent ?? '', 'utf8').digest('base64')}'`);
}

const directives = (policy: string) =>
  new Map(
    policy.split('; ').map((d) => {
      const [name = '', ...values] = d.split(' ');
      return [name, values] as const;
    }),
  );

describe('production CSP', () => {
  it('allows the inline theme script by the hash a browser computes for it', () => {
    const expected = browserHashes(indexHtml);
    expect(expected).toHaveLength(1);
    expect(inlineScriptHashes(indexHtml)).toEqual(expected);
    expect(directives(cspFor(indexHtml)).get('script-src')).toEqual(["'self'", ...expected]);
  });

  it('hashes a CRLF checkout the same, as the parser turns CRLF into LF', () => {
    const crlf = indexHtml.replace(/\r?\n/g, '\r\n');
    expect(crlf).toContain('\r\n');
    expect(inlineScriptHashes(crlf)).toEqual(browserHashes(crlf));
    expect(inlineScriptHashes(crlf)).toEqual(inlineScriptHashes(indexHtml));
  });

  it('hashes no script that has a src', () => {
    const built = '<head><script type="module" crossorigin src="./assets/index-a1b2.js"></script></head>';
    expect(inlineScriptHashes(built)).toEqual([]);
    expect(directives(cspFor(built)).get('script-src')).toEqual(["'self'"]);
  });

  it('puts the policy right after the charset, before the first script', () => {
    const out = withCsp(indexHtml);
    const meta = out.indexOf('<meta http-equiv="Content-Security-Policy"');
    expect(meta).toBeGreaterThan(out.indexOf('<meta charset="UTF-8" />'));
    expect(meta).toBeLessThan(out.indexOf('<script'));
    const parsed = new JSDOM(out).window.document.querySelector('meta[http-equiv="Content-Security-Policy"]');
    expect(parsed?.getAttribute('content')).toBe(cspFor(indexHtml));
  });

  it('allows nothing inline but the hashed script, no eval and no other origin', () => {
    const policy = cspFor(indexHtml);
    expect(policy).not.toMatch(/unsafe-inline|unsafe-eval|unsafe-hashes|trusted-types|data:|blob:|\*|https?:/);
    expect([...directives(policy)].map(([name, values]) => [name, values.filter((v) => !v.startsWith("'sha256-"))])).toEqual([
      ['default-src', ["'none'"]],
      ['script-src', ["'self'"]],
      ['style-src', ["'self'"]],
      ['img-src', ["'self'"]],
      ['font-src', ["'self'"]],
      ['connect-src', ["'self'"]],
      ['manifest-src', ["'self'"]],
      ['worker-src', ["'self'"]],
      ['object-src', ["'none'"]],
      ['base-uri', ["'none'"]],
      ['form-action', ["'none'"]],
    ]);
  });

  it('refuses to build a page without its policy', () => {
    expect(() => withCsp(indexHtml.replace('<meta charset="UTF-8" />', ''))).toThrow(/charset/);
    expect(() => withCsp('<head><script>1</script><meta charset="utf-8"></head>')).toThrow(/before/);
  });

  it('runs at build time only, in the last bucket of index.html hooks', () => {
    const plugin = cspPlugin();
    expect(plugin.apply).toBe('build');
    expect(plugin.enforce).toBe('post');
    expect(plugin.transformIndexHtml).toMatchObject({ order: 'post' });
  });
});
