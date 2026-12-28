import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

import { writeAtomicSync } from './lib/atomic.js';

/** Ba danh sách dưới đây phải khớp AppSettings.swift và HotkeyPrefs.swift (test/settings.test.js so). */
export const THEMES = ['system', 'paper', 'carbon', 'phosphor', 'dusk', 'smoke', 'graphite', 'dial'];
export const LANGS = ['en', 'vi'];
export const HOTKEY_IDS = ['open', 'terminal', 'clip', 'translate', 'palette', 'speak', 'send'];

export function settingsPath() {
  return process.env.DT_SETTINGS || path.join(os.homedir(), '.now-dashboard', 'settings.json');
}

/** Cùng số với HotkeyPrefs.swift và HOT_DEFAULT trong devtools/index.html. */
export function defaultHotkeys() {
  return {
    open: { keyCode: 17, mods: 6144, code: 'KeyT', label: '⌃⌥T', symbol: '⌃⌥' },
    clip: { keyCode: 9, mods: 768, code: 'KeyV', label: '⌘⇧V', symbol: '⌘⇧' },
    translate: { keyCode: 17, mods: 4608, code: 'KeyT', label: '⌃⇧T T', symbol: '⌃⇧' },
    terminal: { keyCode: 50, mods: 6144, code: 'Backquote', label: '⌃⌥`', symbol: '⌃⌥' },
    palette: { keyCode: 40, mods: 256, code: 'KeyK', label: '⌘K', symbol: '⌘' },
    speak: { keyCode: 1, mods: 4608, code: 'KeyS', label: '⌃⇧S', symbol: '⌃⇧' },
    send: { keyCode: 3, mods: 4608, code: 'KeyF', label: '⌃⇧F', symbol: '⌃⇧' },
  };
}

export function defaultSettings() {
  return {
    gateway: { port: 4400 },
    language: 'en',
    theme: 'system',
    hotkeys: defaultHotkeys(),
  };
}

export function portOf(value) {
  const n = Number(value);
  if (!Number.isInteger(n) || n < 1024 || n > 65535) return null;
  return n;
}

export function hotkeyOf(raw) {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null;
  const keyCode = Number(raw.keyCode);
  const mods = Number(raw.mods);
  if (!Number.isInteger(keyCode) || keyCode < 0 || keyCode > 127) return null;
  if (!Number.isInteger(mods) || mods === 0) return null;
  if (typeof raw.code !== 'string' || !raw.code) return null;
  if (typeof raw.label !== 'string' || !raw.label) return null;
  if (typeof raw.symbol !== 'string' || !raw.symbol) return null;
  return { keyCode, mods, code: raw.code, label: raw.label, symbol: raw.symbol };
}

/** Phần thực sự nằm trên đĩa. File thiếu thì object rỗng, không bịa các khóa khác. */
export function readStored(file = settingsPath()) {
  if (!file || !fs.existsSync(file)) return { stored: {} };
  try {
    const parsed = JSON.parse(fs.readFileSync(file, 'utf8'));
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
      return { stored: {}, error: 'file cấu hình không phải object' };
    }
    return { stored: parsed };
  } catch (err) {
    return { stored: {}, error: `không đọc được file cấu hình: ${err.message}` };
  }
}

/** Bản đọc cho người và cho tool: khóa thiếu thì lấy mặc định. */
export function viewSettings(stored = {}) {
  const defaults = defaultSettings();
  const language = LANGS.includes(stored.language) ? stored.language : defaults.language;
  const theme = THEMES.includes(stored.theme) ? stored.theme : defaults.theme;
  const hotkeys = defaultHotkeys();
  const rawHot = stored.hotkeys && typeof stored.hotkeys === 'object' && !Array.isArray(stored.hotkeys)
    ? stored.hotkeys : {};
  for (const id of HOTKEY_IDS) {
    const parsed = hotkeyOf(rawHot[id]);
    if (parsed) hotkeys[id] = parsed;
  }
  return {
    gateway: { port: portOf(stored.gateway?.port) ?? defaults.gateway.port },
    language,
    theme,
    hotkeys,
  };
}

export function writeStored(file, stored) {
  writeAtomicSync(file, `${JSON.stringify(stored, null, 2)}\n`);
}
