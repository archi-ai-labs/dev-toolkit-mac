import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';

import { HOTKEY_IDS, LANGS, THEMES, defaultHotkeys, viewSettings } from '../src/settings.js';

// App Swift và server này đọc chung một file cấu hình. Danh sách bên này thiếu một mục thì
// lựa chọn của người dùng bị đọc thành mặc định, mà không ai báo lỗi.
const read = (p) => fs.readFileSync(new URL(`../../devtools/${p}`, import.meta.url), 'utf8');
const strings = (s) => [...s.matchAll(/"([^"]+)"/g)].map((m) => m[1]);

test('giao diện và ngôn ngữ khớp AppSettings.swift', () => {
  const swift = read('macos/Now/AppSettings.swift');
  assert.deepEqual(THEMES, strings(/static let themes = \[(.*?)\]/.exec(swift)[1]));
  assert.deepEqual(LANGS, strings(/static let languages = \[(.*?)\]/.exec(swift)[1]));
});

test('phím tắt và phím mặc định khớp HotkeyPrefs.swift và index.html', () => {
  const swift = read('macos/Clip/HotkeyPrefs.swift');
  const ids = /static let ids = \[(.*?)\]/.exec(swift)[1].split(',').map((s) => s.trim());
  assert.deepEqual(HOTKEY_IDS, ids);
  const js = defaultHotkeys();
  assert.deepEqual(Object.keys(js).sort(), [...ids].sort());
  const page = /const HOT_DEFAULT = \{\n([\s\S]*?)\n\};/.exec(read('index.html'))[1];
  const MOD = { cmd: 256, shift: 512, opt: 2048, ctrl: 4096 };
  const SWIFT_MOD = { cmdKey: 256, shiftKey: 512, optionKey: 2048, controlKey: 4096 };
  for (const id of ids) {
    const s = new RegExp(`static let ${id}Default = HotkeyBinding\\(.*?carbonMods: UInt32\\((.*?)\\), code: "(.*?)", label: "(.*?)", symbol: "(.*?)"\\)`).exec(swift);
    const mods = s[1].split('|').reduce((n, m) => n + SWIFT_MOD[m.trim()], 0);
    const { keyCode, ...rest } = js[id];
    assert.deepEqual(rest, { mods, code: s[2], label: s[3], symbol: s[4] }, id);
    const h = new RegExp(`${id}: \\{ keyCode: (\\d+), mods: (.*?), code: '(.*?)', label: '(.*?)', symbol: '(.*?)' \\}`).exec(page);
    const pageMods = h[2].split('|').reduce((n, m) => n + MOD[m.trim().slice(4)], 0);
    assert.deepEqual({ keyCode, ...rest }, { keyCode: Number(h[1]), mods: pageMods, code: h[3], label: h[4], symbol: h[5] }, id);
  }
});

test('giao diện smoke và phím speak đã lưu được đọc đúng', () => {
  const speak = { keyCode: 1, mods: 768, code: 'KeyS', label: '⌘⇧S', symbol: '⌘⇧' };
  const v = viewSettings({ theme: 'smoke', hotkeys: { speak } });
  assert.equal(v.theme, 'smoke');
  assert.deepEqual(v.hotkeys.speak, speak);
});
