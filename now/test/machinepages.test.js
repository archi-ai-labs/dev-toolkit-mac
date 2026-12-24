import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

/* System, Health, Open ports and the command bar (devtools/index.html): one verdict on memory, one count of ports, and
   pages found by either language. */
const page = fs.readFileSync(new URL('../../devtools/index.html', import.meta.url), 'utf8');
const cut = (from, to) => { const i = page.indexOf(from), j = page.indexOf(to, i); assert.ok(i > 0 && j > i, from); return page.slice(i, j) };
const run = (code, box = {}) => JSON.parse(vm.runInContext(`(() => { ${code} })()`, vm.createContext(box)));
const fold = cut('const fold = ', '\n');

test('memory: the worse of how much is in use and macOS\'s own word', () => {
  const code = `const levelOf = (k, s) => k === 'pressure' ? (s.pressure >= 4 ? 'bad' : s.pressure >= 2 ? 'warn' : 'ok') : k === 'mem' ? (s.ram?.percent >= 95 ? 'bad' : s.ram?.percent >= 85 ? 'warn' : 'ok') : s[k], RANK = { ok: 0, warn: 1, bad: 2 };
    ${cut('const memKeys = ', 'function meter(')}
    return JSON.stringify([{ pressure: 1, swap: 'bad', ram: { percent: 84 } }, { pressure: 1, ram: { percent: 85 } }, { pressure: 2, ram: { percent: 95 } }, { pressure: 2, swap: 'ok' }, { pressure: 4 }, { compressed: 'warn', swap: 'ok' }].map(memLv))`;
  assert.deepEqual(run(code), ['ok', 'warn', 'bad', 'warn', 'bad', 'warn']);
});
test('a busy chip is no trouble; heat, macOS slowing down and 15 minutes of too much work are', () => {
  const code = `const L = e => e, pct = v => v, nVi = v => v, plural = (n, w) => w, xrW = v => v, SYS = {};
    ${cut('const RANK = ', '\n')}
    ${cut('const M = {', 'const memKeys = ')}
    ${cut('const CPU_KEYS = ', 'function meter(')}
    const at = (o, q = {}) => { const s = { cores: 10, cpu: { total: 100 }, load: [40, 12, 9], thermal: 1, sensors: { gpu: 100, chipC: 90, gpuC: 90, ...q }, ...o }; return worst(s, CPU_KEYS)[1] + ' ' + worst(s, GPU_KEYS)[1] };
    return JSON.stringify([at(), at({ load: [1, 5, 15] }), at({ load: [1, 5, 30] }), at({}, { chipC: 95 }), at({}, { gpuC: 105 }), at({ thermal: 2 }), at({ thermal: 3 }), at({ load: null, sensors: null, thermal: null })])`;
  assert.deepEqual(run(code), ['ok ok', 'warn ok', 'bad ok', 'warn ok', 'ok bad', 'warn warn', 'bad bad', 'ok ok']);
});
test('the page and the right-click menu have the same limits', () => {
  const swift = fs.readFileSync(new URL('../../devtools/macos/Stats/Trend.swift', import.meta.url), 'utf8');
  const js = k => cut(`\n  ${k}: {`, '\n  },').match(/warn: ([\d.]+), bad: ([\d.]+)/).slice(1).map(Number), sw = k => swift.match(new RegExp(`${k} = \\(warm: ([\\d.]+), hot: ([\\d.]+)\\)`)).slice(1).map(Number);
  assert.deepEqual(sw('chipHeat'), js('chipt'));
  assert.deepEqual(sw('queue'), js('load'));
  // The ones a person sets start from the same numbers in both, and no other file of the app keeps any of its own.
  const own = k => swift.match(new RegExp(`${k} = Pair\\(warn: ([\\d.]+), bad: ([\\d.]+)\\)`)).slice(1).map(Number), src = f => fs.readFileSync(new URL('../../devtools/macos/' + f, import.meta.url), 'utf8');
  assert.deepEqual([own('disk'), own('memory'), own('battery')], [js('disk'), js('mem'), js('batt')]);
  assert.deepEqual([own('memory'), own('disk'), own('cpu')], [[85, 95], [80, 90], [80, 95]]);
  const model = src('Health/HealthModel.swift');
  for (const k of ['memoryUsedPercent', 'diskUsedPercent', 'cpuPercent', 'batteryLowPercent']) assert.match(model, new RegExp(`var ${k} = Int\\(LiveLimits\\.standard\\.`), k);
  const alarm = src('Buddy/BuddyInfo.swift').split('enum InfoAlarm')[1].split('struct InfoWatch')[0];
  assert.match(alarm, /LiveLimits\.now/); assert.doesNotMatch(alarm, /static let|\d{2}/);
  assert.match(src('Stats/StatusImage.swift'), /diskLevel: Level \{ LiveLimits\.now\.disk/);
  assert.match(src('Buddy/BuddyRouter.swift'), /InfoAlarm\.level\(\.cpu, r\)/);
  assert.match(cut('  cpu: {', '\n  },'), /info: true/);
});
test('Claude’s week is judged by pace, the same on the page as in the menu bar', () => {
  // The same cases as in devtools/macos/Tests/MenuBar/main.swift.
  const day = 864e5, at = (used, exhaustInMs, known, elapsed) => ({ used, exhaustInMs, known, elapsed });
  const cases = [at(85, null, true, .95), at(60, 2 * day, true, .4), at(80, .7 * day, true, .4), at(97, .2 * day, true, .95), at(100, 0, true, .99), at(100, null, false, null), at(80, null, false, null), at(79, null, false, .01)];
  assert.deepEqual(run(`${cut('function quotaLv(', '/* AI: both tabs')} return JSON.stringify(${JSON.stringify(cases)}.map(quotaLv))`), ['ok', 'warn', 'bad', 'warn', 'bad', 'bad', 'warn', 'ok']);
  assert.equal(page.match(/quotaLv\(w\)/g).length, 3);
});
test('the memory tile, the drawing, the card and Health all ask for that verdict', () => {
  for (const [from, to] of [["const ram = load('RAM'", '\n'], ['function xrUpdate(', '// the machine'], ["const ram = $('#cRam')", '\n'], ["const now = SYS.last, ramLv", '\n']]) assert.match(cut(from, to), /memLv\(|memKeys\(|lv: ml/, from);
});
test('the Overview counts the ports the page counts', () => {
  assert.match(cut("  ports: { name: () => L('Open ports'", "  paste: {"), /const n = portsRows\.length,/);
  assert.match(page, /heroSet\('ports', \{ label: '', big: portsRows\.length/);
});
test('the SSD table is the list the warning names, with its time', () => {
  const swift = fs.readFileSync(new URL('../../devtools/macos/Health/HealthBridge.swift', import.meta.url), 'utf8');
  assert.match(swift, /writers = HealthRules\.writers\(history\)/);
  assert.doesNotMatch(swift, /last\.topWrite/);
  assert.match(cut("const wr = (s.topWrite", '// Footer'), /topWriteSpan/);
});

const rank = (words, q) => run(`${fold} ${cut('function palRank(', '/* The ports page') .split('\nfunction ')[0].split('\n}')[0]}\n}
  return JSON.stringify([palRank({ words: ${JSON.stringify(words)} }, fold(${JSON.stringify(q)}).split(' '))])`)[0];
test('a page answers to both names, marks or not, and to the one word people use for it first', () => {
  const ports = ['Cổng đang mở Open ports', 'Mac Máy', 'port ports cổng localhost'], ai = ['Cổng AI AI port', 'AI', ''];
  for (const q of ['open ports', 'cong dang mo', 'Cổng đang mở', 'Open']) assert.equal(rank(ports, q), 0, q);
  for (const q of ['port', 'cổng', 'cong']) assert.ok(rank(ports, q) < rank(ai, q), q);
  assert.equal(rank(ai, 'ai port'), 0);
  assert.equal(rank(ports, 'mac'), 1);
  assert.equal(rank(ports, 'orts'), 2);
  assert.equal(rank(ports, 'json'), null);
});
test('every page and tool has a Vietnamese name to be found by', () => {
  const vi = cut('const VI_STATIC = {', '\n};'), nav = cut('<nav class="subnav"', '</nav>');
  const names = [...nav.matchAll(/<a [^>]*data-tab[^>]*>(?:<svg.*?<\/svg>)([^<]+)/g)].map(m => m[1].trim());
  assert.ok(names.length > 25);
  for (const n of [...names, ...[...page.matchAll(/data-glabel="([^"]+)"/g)].map(m => m[1])]) assert.ok(vi.includes(`"${n}":`) || ['YouTube', 'JWT', 'Cron', 'Regex', 'Hash'].includes(n), n);   // the same word in both
});

const answers = (q, rows, open = true, fresh = true) => run(`${fold}
  const L = e => e, portsBridge = () => true, portsRows = ${JSON.stringify(rows)}, PAL = { ports: ${fresh} }, palEl = { hidden: ${!open} }, home = s => s, r = [], t = ${JSON.stringify(q)}, lo = t.toLowerCase(); let m;
  const palGo = (title, sub) => ({ title, sub, key: 'Open' }), palPort = () => {};
  ${cut('  // A small number is a port', "  if (/^(now|bây giờ")}
  const p = ${cut('/^-?\\d{1,8}(', ' ? null : parseTs(t)')};
  return JSON.stringify({ r, date: !p })`);
const row = { port: 3000, name: 'node', owner: 'shop', cwd: '/w/shop', local: true };
test('a number that is an open port offers that port, and no day in 1970', () => {
  for (const q of ['3000', ':3000', 'port 3000', 'cổng 3000', 'cong 3000', 'localhost:3000']) assert.deepEqual(answers(q, [row]).r, [{ title: 'Port 3000: shop', sub: 'node · /w/shop', key: 'Open' }], q);
  assert.equal(answers('3000', [row]).date, false);
});
test('a number nobody holds says so, once the list is fresh', () => {
  assert.equal(answers('3999', [row]).r[0].title, 'Port 3999 looks free');
  assert.equal(answers('3999', [row], true, false).r[0].title, 'Port 3999: looking…');
  assert.deepEqual(answers('3999', [row], false).r, []);
});
test('a real timestamp is still a time, never a port', () => {
  for (const q of ['1731200000', '1731200000000', '999999999']) { const a = answers(q, [row]); assert.deepEqual([a.r, a.date], [[], true], q) }
  for (const q of ['70000', '0', '20261224']) { const a = answers(q, [row]); assert.deepEqual([a.r, a.date], [[], false], q) }
});
