import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

/* The start page and "only the basic pages" (devtools/index.html, Tools/FirstRun.swift): what somebody new sees, and that
   somebody who had Dev Buddy before sees every page as it was. */
const page = fs.readFileSync(new URL('../../devtools/index.html', import.meta.url), 'utf8');
const swift = fs.readFileSync(new URL('../../devtools/macos/Tools/FirstRun.swift', import.meta.url), 'utf8');
const cut = (from, to) => { const i = page.indexOf(from), j = page.indexOf(to, i); assert.ok(i > 0 && j > i, from); return page.slice(i, j) };
const nav = cut('<nav class="subnav"', '</nav>');
const links = [...nav.matchAll(/<(a|button|span) ([^>]*data-g=[^>]*|[^>]*id="startAll"[^>]*)>/g)].map(m => {
  const at = k => m[2].match(new RegExp(`(?:^| )${k}="?([\\w-]+)`))?.[1];
  return { id: at('id') || '', dataset: { tab: at('data-tab'), sec: at('data-sec'), g: at('data-g') } };
});
/* Runs the page's own rules on the real links; `did` may open pages first. */
const shown = (start, tab, did = '') => {
  const box = { window: { APP_START: start }, sent: [], links, tab };
  return JSON.parse(vm.runInContext(`(() => {
    let setSec = 'app'; const appCtl = () => ({ postMessage: b => { sent.push(b); return Promise.resolve() } });
    const el = { toggleAttribute() {}, set hidden(v) {} }, $ = () => el;
    ${cut('const TAB_GRP = ', '\n')}
    ${cut('const START = {', 'function startRail()')}
    function startRail() {}
    ${did}
    return JSON.stringify({ home: homeTab(), sent, seen: links.filter(a => !startHides(a, tab)).map(a => a.id === 'startAll' ? 'all' : startKey(a.dataset.tab, a.dataset.sec)) });
  })()`, vm.createContext(box)));
};

test('somebody who had Dev Buddy before: every link is there, and it opens on the Overview', () => {
  for (const start of [undefined, { simple: false, done: [], shown: [] }]) {
    const r = shown(start, 'home');
    assert.equal(r.home, 'home');
    assert.deepEqual(links.filter(a => a.id !== 'startAll' && a.dataset.tab !== 'start').length, r.seen.length);
    assert.ok(!r.seen.includes('all') && !r.seen.includes('start'));
  }
});
test('somebody new: the start, the Mac, the clipboard and the settings that matter', () => {
  const r = shown({ simple: true, done: [], shown: [] }, 'start');
  assert.equal(r.home, 'start');
  assert.deepEqual(r.seen.sort(), ['all', 'clip', 'clipset', 'health', 'set-about', 'set-app', 'set-keys', 'set-lang', 'set-macs', 'set-perm', 'set-theme', 'start', 'sys']);
});
test('a page opened by name stays, and the app is told once', () => {
  const r = shown({ simple: true, done: [], shown: ['vault'] }, 'habits', "startOpened('habits'); startOpened('habits'); startOpened('sys')");
  assert.ok(r.seen.includes('habits') && r.seen.includes('vault') && !r.seen.includes('ports'));
  assert.deepEqual(r.sent, [{ start: { shown: 'habits' } }]);
});
test('the start seen again by somebody who has everything hides nothing', () => {
  const r = shown({ simple: false }, 'start');
  assert.ok(r.seen.includes('start') && r.seen.includes('home') && !r.seen.includes('all'));
});
test('the page and the app name the same four things', () => {
  const js = cut('const START_STEPS = ', '\n').match(/'(\w+)'/g).map(s => s.slice(1, -1));
  assert.deepEqual(swift.match(/\[("clip"[^\]]+)\]\.contains/)[1].match(/\w+/g), js);
  for (const id of js) assert.match(cut('function startSteps()', 'function startPaint()'), new RegExp(`\\n    ${id}: \\{ name`));
});
test('"Show everything" in the column is no page link', () => {
  assert.match(cut("$('#subnav').addEventListener('click'", '});'), /a\.id === 'startAll'\) \{ startAll\(\); return \}/);
});
