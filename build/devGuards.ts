import type { Connect, Plugin } from 'vite';

// Vite's dev server answers GET /__open-in-editor?file=<any absolute path> by opening that file in
// the developer's editor. It checks the Host header but not who sent the request, so any web page
// open in the same browser can fire it at localhost:5173 with an <img> or a no-cors fetch; keeping
// the server off the LAN does not close that route. launch-editor, which does the opening, had a
// command-execution advisory in Oct 2026 (GHSA-r825-w8mm-5pxw), so a later bug of that kind would
// be one page visit away.
//
// Browsers send Sec-Fetch-Site on every request: 'cross-site' or 'same-site' from another page,
// 'none' from the address bar. Vite's error overlay opens files with a same-origin fetch, and
// command-line tools and browsers without Fetch Metadata send no header at all.

export const openInEditorGuard: Connect.NextHandleFunction = (req, res, next) => {
  const site = req.headers['sec-fetch-site'];
  if (site === undefined || site === 'same-origin') return next();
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
