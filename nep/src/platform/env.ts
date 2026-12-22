// Platform detection. No compile-time Capacitor dependency in v1.

import { inDevBuddy } from './host';

interface CapacitorGlobal {
  isNativePlatform?: () => boolean;
}

/** Inside an app, not a browser: Capacitor, or Dev Buddy's web view (platform/host.ts). No service worker, no
 *  "add to Home Screen". */
export function isNative(): boolean {
  const cap = (globalThis as { Capacitor?: CapacitorGlobal }).Capacitor;
  if (cap?.isNativePlatform?.() === true) return true;
  const w = globalThis as { webkit?: { messageHandlers?: { nep?: unknown } } };
  return w.webkit?.messageHandlers?.nep !== undefined;
}

export function isIOS(): boolean {
  if (typeof navigator === 'undefined') return false;
  const ua = navigator.userAgent;
  // iPadOS 13+ reports as Mac; touch points tell it apart.
  return /iPad|iPhone|iPod/.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1);
}

export function isAndroid(): boolean {
  return typeof navigator !== 'undefined' && /Android/.test(navigator.userAgent);
}

export function isStandalone(): boolean {
  if (typeof window === 'undefined') return false;
  const nav = navigator as Navigator & { standalone?: boolean };
  return nav.standalone === true || window.matchMedia?.('(display-mode: standalone)').matches === true;
}

export function canVibrate(): boolean {
  return typeof navigator !== 'undefined' && typeof navigator.vibrate === 'function';
}

/** Sets <html data-theme> ('system' removes it, so the media query decides) and the browser /
 *  status-bar colour to match. */
export function applyTheme(theme: 'system' | 'light' | 'dark'): void {
  if (typeof document === 'undefined') return;
  const root = document.documentElement;
  // Inside Dev Buddy the panel's theme decides, not the page's own setting: PanelLayout.dress says whether
  // it is light or dark, or nothing when it follows the Mac.
  const host = root.dataset.hostTheme;
  if (host === 'light' || host === 'dark') theme = host;
  else if (inDevBuddy()) theme = 'system';
  if (theme === 'system') delete root.dataset.theme;
  else root.dataset.theme = theme;
  syncThemeColor(theme);
}

type Scheme = 'light' | 'dark';

/** index.html declares one <meta name="theme-color"> per OS scheme (media query), each holding that
 *  theme's paper colour. Their media queries only know the OS scheme, so an explicit Sáng/Tối
 *  gives both metas the chosen theme's colour; 'system' gives each its own back. The colours are
 *  read from index.html (kept in data-scheme-color), so tokens.css and index.html stay the only
 *  places that spell them. */
function syncThemeColor(theme: 'system' | Scheme): void {
  const metas = [...document.querySelectorAll<HTMLMetaElement>('meta[name="theme-color"]')];
  const schemeOf = (m: HTMLMetaElement): Scheme => (/dark/.test(m.getAttribute('media') ?? '') ? 'dark' : 'light');
  // Record every original before changing any, so a later 'system' can restore them.
  for (const m of metas) m.dataset.schemeColor ??= m.getAttribute('content') ?? '';
  const colourOf = (scheme: Scheme) => metas.find((m) => schemeOf(m) === scheme)?.dataset.schemeColor;
  for (const m of metas) {
    const colour = colourOf(theme === 'system' ? schemeOf(m) : theme) ?? m.dataset.schemeColor;
    if (colour) m.setAttribute('content', colour);
  }
}

export function prefersReducedMotion(): boolean {
  return typeof window !== 'undefined' && window.matchMedia?.('(prefers-reduced-motion: reduce)').matches === true;
}
