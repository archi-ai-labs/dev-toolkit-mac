import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

/* Health › Limits (devtools/index.html): what a drag, a key or a typed number may become, and one set of limits on every page.
   The file itself, the days and the suggestions are tested in devtools/macos/Tests/Health. */
const read = f => fs.readFileSync(new URL('../../devtools/' + f, import.meta.url), 'utf8');
const page = read('index.html');
const cut = (from, to) => { const i = page.indexOf(from), j = page.indexOf(to, i); assert.ok(i > 0 && j > i, from); return page.slice(i, j) };
const run = code => JSON.parse(vm.runInContext(`(() => { const L = e => e, LOC = 'en-GB'; ${cut('const hlN = ', '\n')} ${code} })()`, vm.createContext({})));
const pure = cut('const LIM_N = {', 'const limBy = ');
const swap = { id: 'swap.used', warn: 8, bad: 16, warn0: 8, bad0: 16, min: 1, max: 128, step: 1, now: 9.4, on: true, days: [['a', 4], ['b', 9], ['c', 17]] };
const cap = { id: 'bat.capacity', warn: 80, bad: 70, warn0: 80, bad0: 70, min: 50, max: 100, step: 1, lower: true, whole: true, now: 88, on: true, days: [] };
const wear = { ...swap, id: 'ssd.wear', warn: 1, bad: 2, max: 10, whole: true, atLeast: true };
const call = (f, ...a) => run(`${pure} return JSON.stringify(${f}(...${JSON.stringify(a)}) ?? null)`);

test('a drag lands on a step, in range, and never crosses the other limit', () => {
  for (const [m, k, v, want] of [[swap, 'warn', 11.6, 12], [swap, 'warn', 40, 15], [swap, 'warn', -5, 1], [swap, 'bad', 3, 9], [swap, 'bad', 900, 128], [{ ...swap, warn: 12.5 }, 'bad', 2, 13.5],
    [cap, 'warn', 60, 71], [cap, 'bad', 95, 79], [cap, 'bad', 10, 50], [wear, 'warn', 5, 1], [{ ...swap, step: .5, warn: 1, bad: 3, min: .5 }, 'warn', 1.6, 1.5]]) assert.equal(call('limMove', m, k, v), want, `${m.id} ${k} ${v}`);
});
test('a typed number: a comma or a point, in range, serious beyond attention', () => {
  assert.deepEqual(call('limRead', swap, 'warn', ' 12,5 '), { v: 12.5 });
  assert.deepEqual(call('limRead', cap, 'warn', '82.4'), { v: 82 });
  for (const t of ['', 'abc', '-1', '1e3', '129', '0', '1.2.3', 'NaN', 'Infinity']) assert.match(call('limRead', swap, 'warn', t).why, /from 1 to 128/, t);
  assert.match(call('limRead', swap, 'warn', '16').why, /higher/);
  assert.match(call('limRead', swap, 'bad', '8').why, /higher/);
  assert.match(call('limRead', cap, 'bad', '80').why, /lower/);
});
test('the days over a limit and the state now', () => {
  assert.deepEqual([call('limDays', swap, 8), call('limDays', swap, 17), call('limDays', { ...wear, days: [['a', 1], ['b', 0]] }, 1)], [2, 0, 1]);
  assert.deepEqual([swap, { ...swap, now: 17 }, { ...swap, now: 8 }, { ...swap, now: null }, { ...swap, on: false }, { ...cap, now: 69 }].map(m => call('limLevel', m)), ['warn', 'bad', 'ok', 'ok', 'off', 'bad']);
});
test('the scale holds the days, both limits and a suggestion, within what can be set', () => {
  for (const [m, s] of [[swap], [swap, { bad: 60 }], [{ ...swap, now: 41 }], [{ ...swap, bad: 127 }], [{ ...swap, days: [] }]]) {
    const [lo, hi] = call('limScale', m, s); assert.equal(lo, 0); assert.ok(hi >= Math.max(m.bad, m.now, s?.bad ?? 0) && hi <= m.max, `${hi}`);
  }
  assert.deepEqual(call('limScale', cap), [50, 100]);
});
test('Health and System give the same verdict, whatever the limits are', () => {
  const T = { swapUsedGB: 12, swapUsedSeriousGB: 20, batteryTempC: 38, batteryTempSeriousC: 43, batteryCapacityPercent: 85, batteryCapacitySeriousPercent: 75, memoryUsedPercent: 70, memoryUsedSeriousPercent: 80, diskUsedPercent: 75, diskUsedSeriousPercent: 85, batteryLowPercent: 38, batteryLowSeriousPercent: 12, off: [] };
  const code = t => `const M = { swap: { dir: 'up', max: 20, get: s => s }, btemp: { dir: 'up', max: 55, get: s => s }, bhealth: { dir: 'down', min: 50, get: s => s }, mem: { dir: 'up', max: 100, get: s => s }, disk: { dir: 'up', max: 100, get: s => s }, batt: { dir: 'down', min: 0, get: s => s } };
    ${cut('const HL_LIMITS = ', 'healthBridge()?.postMessage')} ${cut('function levelOf(', '/* Memory has one verdict')}
    const t = ${JSON.stringify(t)}; hlShare(t);
    return JSON.stringify(Object.entries(HL_SHARED).flatMap(([k, id]) => [8, 12, 12.1, 20, 20.1, 38, 38.1, 43.5, 70, 75, 80, 85, 90].map(v => [k, v, levelOf(k, v), hlLevel(t, id, v)])))`;
  for (const t of [T, { ...T, off: ['swap.used', 'bat.temp'] }]) for (const [k, v, sys, health] of run(code(t))) assert.equal(sys, health, `${k} ${v}`);
  // What is in use right now counts from the limit itself.
  const at = Object.fromEntries(run(code(T)).map(([k, v, l]) => [k + v, l]));
  assert.deepEqual(['mem70', 'mem80', 'disk75', 'disk85', 'batt38', 'batt12', 'swap12'].map(k => at[k]), ['warn', 'bad', 'warn', 'bad', 'warn', 'bad', 'ok']);
  assert.deepEqual(run(code({ ...T, off: ['swap.used'] })).filter(r => r[0] === 'swap').map(r => r[2]), Array(13).fill('info'));
});
test('the page knows every measure the app has, and its keys in the file', () => {
  const swift = read('macos/Health/HealthLimits.swift'), model = read('macos/Health/HealthModel.swift');
  const ids = [...cut('const LIM_N = {', '\n};').matchAll(/(?:'([a-z.]+)'|(uptime)): \[/g)].map(m => m[1] || m[2]);
  const cases = swift.slice(swift.indexOf('enum HealthMeasure'), swift.indexOf('/// Limits that make sense')), raw = [...cases.matchAll(/"([a-z]+\.[a-z]+)"/g)].map(m => m[1]).concat('uptime');
  assert.deepEqual(ids.sort(), raw.sort());
  for (const [, k] of cut('const HL_LIMITS = ', '};').matchAll(/'([a-zA-Z]+)'(?=[,\]])/g)) assert.match(model, new RegExp(`(?:var |, )${k} = `), k);
});
test('memory, disk, CPU and battery: from 0 to 100%, from the limit itself, and said to be colours only', () => {
  const m = { id: 'mem.used', warn: 85, bad: 95, min: 10, max: 100, step: 1, whole: true, atLeast: true, on: true, days: [] }, low = { ...m, id: 'bat.low', warn: 20, bad: 10, min: 1, max: 80, lower: true };
  assert.deepEqual(call('limScale', m), [0, 100]); assert.deepEqual(call('limScale', low), [0, 100]);
  assert.deepEqual([84, 85, 95].map(now => call('limLevel', { ...m, now })), ['ok', 'warn', 'bad']);
  assert.deepEqual([21, 20, 10].map(now => call('limLevel', { ...low, now })), ['ok', 'warn', 'bad']);
  assert.equal(call('limMove', low, 'bad', 40), 19);
  const live = read('macos/Health/HealthLimits.swift').match(/var live: Bool \{ \[(.*?)\]/)[1].split(',').length;
  assert.equal(cut('const LIM_NOTE = {', '\n};').match(/^  '/gm).length, live);
});
test('nothing is used or sent by itself', () => {
  assert.equal(page.match(/suggest: how/g).length, 1);
  assert.match(cut('async function limSuggest(', '\n}'), /LIM\.sug = list/);
  assert.doesNotMatch(cut('async function limSuggest(', '\n}'), /limSave|limTake/);
});

test('a group title stands above its items: one shared style, an icon, ink, bolder and larger', () => {
  const css = sel => { const i = page.indexOf('\n' + sel + '{'); assert.ok(i > 0, sel); return page.slice(i, page.indexOf('}', i)) };
  const title = css('.subnav-sep,.grp-t'), item = css('.grp-in');
  assert.match(title, /font:650 13\.5px[^;]*;color:var\(--ink\)/);
  assert.match(item, /font-weight:450;color:var\(--mute\)/);
  const list = cut('function limList() {', '\nfunction ');
  assert.match(list, /role="group" aria-labelledby/); assert.match(list, /grpTitle\(icon, name\(\)/); assert.match(list, /class="grp-in"/);
  for (const [, id] of cut('const LIM_G = ', '\n').matchAll(/\['\w+', '(\w+)'/g)) assert.ok(page.includes(`id="i-${id}"`), `icon ${id}`);
  assert.doesNotMatch(page, /\.lim-l p\{/, 'the list has no title style of its own');
});
test('chart axis: round steps, few lines, the highest column stays inside', () => {
  const gx = cut('function gxStep(', 'const gxGrid');
  const at = code => run(`${gx} return JSON.stringify(${code})`);
  for (const v of [.4, 3, 9.4, 17, 100, 234, 1240, 98000]) {
    const top = at(`gxTop(${v}, 3)`), ticks = at(`gxTicks(0, ${top}, 3)`);
    assert.ok(top >= v && top < v * 2.6, `top of ${v}: ${top}`);
    assert.ok(ticks.length >= 2 && ticks.length <= 6, `ticks of ${v}: ${ticks}`);
    assert.equal(ticks[0], 0); assert.equal(ticks.at(-1), top);
  }
  for (const [lo, hi] of [[78, 95], [1, 5], [40, 128]]) assert.ok(at(`gxTicks(${lo}, ${hi}, 4)`).every(t => t >= lo && t <= hi));
});
test('a live chart rewrites its lines each tick, the grid only when its scale changes', () => {
  assert.match(page, /dataset\.top !== |dataset\.top != /);
});
test('few measures at first: the main ones, and any with something to say', () => {
  const src = pure + cut('const LIM_MAIN = ', 'const limIn = '), shown = (m, ...a) => run(`${src} return JSON.stringify(limShown(${JSON.stringify(m)}, ${a[0] ?? false}, new Set(${JSON.stringify(a[1] ?? [])}), ${JSON.stringify(a[2] ?? '')}, ${JSON.stringify(a[3] ?? null)}))`);
  const quiet = { ...swap, id: 'proc.ram', now: 1 };
  assert.equal(shown(quiet), false);
  assert.equal(shown({ ...quiet, id: 'swap.used' }), true);
  for (const m of [{ ...quiet, now: 9 }, { ...quiet, now: 20 }, { ...quiet, warn: 7 }, { ...quiet, on: false }]) assert.equal(shown(m), true, JSON.stringify(m));
  assert.equal(shown(quiet, true), true); assert.equal(shown(quiet, false, ['proc.ram']), true); assert.equal(shown(quiet, false, [], 'proc.ram'), true); assert.equal(shown(quiet, false, [], '', { warn: 9 }), true);
  const main = run(`${src} return JSON.stringify(LIM_MAIN)`);
  assert.ok(main.length <= 5); for (const id of main) assert.ok(pure.includes(`'${id}'`), id);
});
