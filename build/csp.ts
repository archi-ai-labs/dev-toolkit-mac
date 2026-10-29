import { createHash } from 'node:crypto';
import type { Plugin } from 'vite';

// The production Content-Security-Policy, written into index.html as a <meta> at build time
// (ARCHITECTURE §9). The app makes no network request and loads nothing from another origin, so
// every directive is 'self' or 'none'. The one inline script, the first-paint theme snippet, is
// allowed by the sha256 of its text in the final HTML, computed here on every build, so editing
// that snippet can never ship a stale hash.
//
// Constraints behind each directive:
// - style-src 'self' needs no 'unsafe-inline': React applies style props through CSSOM, which CSP
//   does not govern. If a dependency ever calls setAttribute('style'), add
//   style-src-attr 'unsafe-inline' rather than widening style-src.
// - img-src and font-src are 'self' because the build inlines no data: URI today. If an asset ever
//   falls under build.assetsInlineLimit, set that limit to 0 or add data: to that one directive.
// - form-action 'none' holds because the only <form> (StatementEditor) calls preventDefault first.
// - No Trusted Types: require-trusted-types-for 'script' refuses workbox-window's
//   navigator.serviceWorker.register('./sw.js').
// - A <meta> policy cannot carry frame-ancestors, sandbox or reporting. The host sends those as
//   headers (ARCHITECTURE §9 "Deploy"); copying this policy into a header would pin a hash that
//   goes stale the next time the theme snippet changes.

/** A classic inline script: a <script> element without a src attribute. */
const INLINE_SCRIPT = /<script(?![^>]*\ssrc\s*=)[^>]*>([\s\S]*?)<\/script\s*>/gi;
/** The policy goes right after the charset, ahead of every script the browser could run. */
const CHARSET = /<meta\s+charset=["']?utf-8["']?\s*\/?>/i;

/**
 * The CSP source for each inline script. A browser hashes the text its HTML parser produced, and
 * the parser turns CRLF and lone CR into LF first, so a CRLF checkout must hash the same.
 */
export function inlineScriptHashes(html: string): string[] {
  const hashes = [...html.matchAll(INLINE_SCRIPT)].map((m) => {
    const text = (m[1] ?? '').replace(/\r\n?/g, '\n');
    return `'sha256-${createHash('sha256').update(text, 'utf8').digest('base64')}'`;
  });
  return [...new Set(hashes)];
}

export function cspFor(html: string): string {
  return [
    "default-src 'none'",
    ["script-src 'self'", ...inlineScriptHashes(html)].join(' '),
    "style-src 'self'",
    "img-src 'self'",
    "font-src 'self'",
    "connect-src 'self'",
    "manifest-src 'self'",
    "worker-src 'self'",
    "object-src 'none'",
    "base-uri 'none'",
    "form-action 'none'",
  ].join('; ');
}

/** Throws rather than ship a page without its policy, or with a script the policy comes too late for. */
export function withCsp(html: string): string {
  const charset = CHARSET.exec(html);
  if (!charset) throw new Error('nep:csp: index.html has no <meta charset="UTF-8" /> to put the policy after');
  const at = charset.index + charset[0].length;
  if (/<script\b/i.test(html.slice(0, at))) throw new Error('nep:csp: a <script> comes before <meta charset>');
  const meta = `<meta http-equiv="Content-Security-Policy" content="${cspFor(html)}" />`;
  return `${html.slice(0, at)}\n    ${meta}${html.slice(at)}`;
}

/**
 * Build only: the dev server injects inline scripts (the React Refresh preamble) this policy refuses.
 * vite-plugin-pwa:build also transforms index.html with enforce 'post' and order 'post', and would
 * run after a plain plugin, so any inline script it injects (injectRegister 'inline') would ship
 * without a hash. enforce 'post', with this plugin listed after VitePWA(...) in vite.config.ts,
 * makes this the last user hook to see the HTML. Vite's own later steps only replace asset
 * placeholders, so the hashed bytes are the bytes that ship.
 */
export function cspPlugin(): Plugin {
  return {
    name: 'nep:csp',
    apply: 'build',
    enforce: 'post',
    transformIndexHtml: { order: 'post', handler: withCsp },
  };
}
