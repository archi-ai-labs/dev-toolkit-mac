import type { Connect, Plugin } from 'vite';

// Vite's dev server answers GET /__open-in-editor?file=<any absolute path> by opening that file in
// the developer's editor. It checks the Host header but not who sent the request, so any web page
// open in the same browser can fire it at localhost:5173 with an <img> or a no-cors fetch, and under
// `npm run dev:lan` any peer on the Wi-Fi can send it with curl. launch-editor, which does the
// opening, had a command-execution advisory in Oct 2026 (GHSA-r825-w8mm-5pxw), so a later bug of
// that kind would be one page visit or one LAN request away.
//
// Two rules, both required:
// - The request comes from this machine. A LAN peer's curl carries no Fetch Metadata, so the header
//   rule alone lets it through. The developer's own browser on http://<mac-ip>:5173 also arrives
//   from the LAN address and loses click-to-open, which only the phone needs that URL for.
// - Browsers send Sec-Fetch-Site on every request: 'cross-site' or 'same-site' from another page,
//   'none' from the address bar. Vite's error overlay opens files with a same-origin fetch, and
//   command-line tools and browsers without Fetch Metadata send no header at all.

/** How Node reports a loopback peer: IPv4, IPv6, and IPv4 on a dual-stack socket. */
const LOOPBACK = new Set(['127.0.0.1', '::1', '::ffff:127.0.0.1']);

export const openInEditorGuard: Connect.NextHandleFunction = (req, res, next) => {
  const site = req.headers['sec-fetch-site'];
  // `?.`: a socket that has already closed can report no address, and that is refused too.
  const local = LOOPBACK.has(req.socket?.remoteAddress ?? '');
  if (local && (site === undefined || site === 'same-origin')) return next();
  res.statusCode = 403;
  res.end();
};

/** Dev server only: `vite preview` and production builds serve no /__open-in-editor. */
export function guardOpenInEditor(): Plugin {
  return {
    name: 'nep:guard-open-in-editor',
    apply: 'serve',
    // Mounted here, not from a returned post hook, so it runs before Vite mounts its own
    // /__open-in-editor handler.
    configureServer(server) {
      server.middlewares.use('/__open-in-editor', openInEditorGuard);
    },
  };
}
