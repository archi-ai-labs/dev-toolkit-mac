import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

/* The Overview's tiles (devtools/index.html): a tile added in a new version joins an arranged page once, at the end. */
const page = fs.readFileSync(new URL('../../devtools/index.html', import.meta.url), 'utf8');
const cut = (from, to) => { const i = page.indexOf(from), j = page.indexOf(to, i); assert.ok(i > 0 && j > i, from); return page.slice(i, j) };
const code = cut('const HOME_DEFAULT = ', 'const HOME_SIZE = ') + cut('function homeRead() {', 'let homeTiles = ');

/** Opens the page with what is saved; returns the tiles and the storage after it. */
function open(saved) {
  const kept = { ...saved };
  const HOME = Object.fromEntries(['today', 'quota', 'sess', 'cpu', 'ram', 'ports', 'health', 'io', 'paste', 'tools', 'buddy', 'ai', 'gpu'].map(k => [k, { sizes: 'swbf' }]));
  const box = { HOME, LS: { get: (k, d) => k in kept ? kept[k] : d, set: (k, v) => { kept[k] = v } } };
  vm.createContext(box);
  const tiles = vm.runInContext(`(() => { ${code}; return JSON.stringify({ tiles: homeRead().map(t => t[0] + ':' + t[1]), was: HOME_WAS, def: HOME_DEFAULT.map(t => t.join(':')) }) })()`, box);
  return { ...JSON.parse(tiles), kept };
}
const mine = '[["ram","w"],["today","f"],["cpu","s"]]';

test('nothing saved: the default page, with the Dev Buddy and AI spend tiles in it', () => {
  const o = open({});
  assert.deepEqual(o.tiles, o.def);
  assert.ok(o.tiles.includes('buddy:s') && o.tiles.includes('ai:b'));
});
test('a page nobody arranged moves to the new default', () => {
  for (const was of open({}).was) { const o = open({ 'dt.home': was }); assert.deepEqual(o.tiles, o.def) }
});
test('an arranged page keeps its order and sizes, the new tiles come last and are saved', () => {
  const o = open({ 'dt.home': mine });
  assert.deepEqual(o.tiles, ['ram:w', 'today:f', 'cpu:s', 'buddy:s', 'ai:b']);
  assert.equal(o.kept['dt.home'], '[["ram","w"],["today","f"],["cpu","s"],["buddy","s"],["ai","b"]]');
});
test('taken off, it does not come back', () => {
  const { kept } = open({ 'dt.home': mine });
  assert.deepEqual(open({ ...kept, 'dt.home': mine }).tiles, ['ram:w', 'today:f', 'cpu:s']);
});
test('taken off the default page, it does not come back either', () => {
  const { kept, def } = open({});
  const left = JSON.stringify(def.map(t => t.split(':')).filter(t => t[0] !== 'buddy'));
  assert.ok(!open({ ...kept, 'dt.home': left }).tiles.includes('buddy:s'));
});
test('already there: not twice, and its size stays', () => {
  assert.deepEqual(open({ 'dt.home': '[["buddy","w"],["cpu","s"]]' }).tiles, ['buddy:w', 'cpu:s', 'ai:b']);
});
test('Dev Buddy joined earlier and was taken off: only AI spend joins', () => {
  assert.deepEqual(open({ 'dt.home': '[["cpu","s"]]', 'dt.homeTold': 'buddy' }).tiles, ['cpu:s', 'ai:b']);
});
test('something unreadable saved: the default page', () => {
  const o = open({ 'dt.home': '{' });
  assert.deepEqual(o.tiles, o.def);
});
