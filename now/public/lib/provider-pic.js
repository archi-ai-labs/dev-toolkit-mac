/**
 * A small picture beside each AI's name in the quota card.
 *
 * Dev Buddy hands over the icon of the maker's own app when it is installed on this Mac (`window.APP_ICONS`, read at run
 * time), so no logo is in this public repository. Without one the picture is ours: plain shapes in colors close to the
 * maker's, and never the shape of the logo.
 */
import { html } from './dom.js';

const DRAWN = {
  // A speech bubble.
  Claude: html`<rect width="16" height="16" rx="4" fill="#C96F4E"/><path d="M4.5 3.5h7A1.5 1.5 0 0 1 13 5v4a1.5 1.5 0 0 1-1.5 1.5H8L5 13v-2.5h-.5A1.5 1.5 0 0 1 3 9V5a1.5 1.5 0 0 1 1.5-1.5z" fill="#FFF4EC"/>`,
  // Twins, as the name says.
  Gemini: html`<rect width="16" height="16" rx="4" fill="#E4EBFF"/><circle cx="5.3" cy="5.4" r="2.2" fill="#3F7DF0"/><path d="M1.8 13a3.5 4.2 0 0 1 7 0z" fill="#3F7DF0"/><circle cx="10.7" cy="5.4" r="2.2" fill="#9A6BE0"/><path d="M7.2 13a3.5 4.2 0 0 1 7 0z" fill="#9A6BE0"/>`,
  // An open book: a codex.
  Codex: html`<rect width="16" height="16" rx="4" fill="#15966F"/><path d="M7.5 5C6 3.9 4.3 3.7 2.5 4v7.6c1.8-.3 3.5-.1 5 1zM8.5 5c1.5-1.1 3.2-1.3 5-1v7.6c-1.8-.3-3.5-.1-5 1z" fill="#F2FFFA"/>`,
  // A text cursor.
  Cursor: html`<rect width="16" height="16" rx="4" fill="#3A3D42"/><path d="M5.5 3.5c1.5 0 2.5.5 2.5 1.5 0-1 1-1.5 2.5-1.5M8 5v6M5.5 12.5c1.5 0 2.5-.5 2.5-1.5 0 1 1 1.5 2.5 1.5" fill="none" stroke="#F1F1F1" stroke-width="1.4" stroke-linecap="round"/>`,
  // A balloon.
  Antigravity: html`<rect width="16" height="16" rx="4" fill="#DDF0F7"/><path d="M8 2.5a4 4 0 0 1 4 4c0 2-1.5 3.2-2.5 4h-3C5.5 9.700 4 8.5 4 6.5a4 4 0 0 1 4-4z" fill="#2E8FC0"/><rect x="6.5" y="11.5" width="3" height="2.2" rx=".6" fill="#E0913A"/>`,
};

export function providerPic(name) {
  const own = globalThis.APP_ICONS?.[name];
  if (typeof own === 'string' && own.startsWith('data:image/png;base64,')) return html`<img class="dt-pic" src="${own}" alt="" width="16" height="16">`;
  return DRAWN[name] ? html`<svg class="dt-pic" viewBox="0 0 16 16" width="16" height="16" aria-hidden="true">${DRAWN[name]}</svg>` : '';
}
