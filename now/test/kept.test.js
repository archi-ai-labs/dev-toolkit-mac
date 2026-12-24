import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import { readFileSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { keptAnswer, forgetExcept, KEEP_MS } from '../src/lib/kept.js';

async function repo() {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'nowdash-kept-'));
  await fs.mkdir(path.join(dir, '.git', 'logs'), { recursive: true });
  for (const f of ['HEAD', 'index', 'logs/HEAD']) await fs.writeFile(path.join(dir, '.git', f), 'x');
  return dir;
}
const counter = () => {
  let n = 0;
  return { read: async () => ({ n: ++n, list: [] }), get asked() { return n; } };
};

test('kept while nobody looks, asked every time for somebody who does', async (t) => {
  const dir = await repo();
  t.after(() => fs.rm(dir, { recursive: true }));
  const c = counter();
  await keptAnswer(dir, 'a', KEEP_MS, c.read);
  await keptAnswer(dir, 'a', KEEP_MS, c.read);
  assert.equal(c.asked, 1);
  assert.equal((await keptAnswer(dir, 'a', 0, c.read)).n, 2, 'somebody looks: fresh');
  assert.equal((await keptAnswer(dir, 'a', KEEP_MS, c.read)).n, 2, 'and that fresh one is the one kept');
  assert.equal((await keptAnswer(dir, 'b', KEEP_MS, c.read)).n, 3, 'another question has its own answer');
});

test('a commit, a checkout or `git add` ends it at once; age ends it too', async (t) => {
  const dir = await repo();
  t.after(() => fs.rm(dir, { recursive: true }));
  const c = counter();
  let time = 1_000_000;
  const ask = () => keptAnswer(dir, 'a', KEEP_MS, c.read, undefined, () => time);
  await ask();
  for (const [i, f] of ['HEAD', 'index', 'logs/HEAD'].entries()) {
    const at = new Date(Date.now() + 10_000 * (i + 1));
    await fs.utimes(path.join(dir, '.git', f), at, at);
    assert.equal((await ask()).n, i + 2, f);
  }
  time += KEEP_MS - 1;
  assert.equal((await ask()).n, 4);
  time += 1;
  assert.equal((await ask()).n, 5);
});

test('a failed answer is not kept, a changed copy does not spoil the next one, gone repositories are forgotten', async (t) => {
  const dir = await repo();
  t.after(() => fs.rm(dir, { recursive: true }));
  const c = counter();
  await keptAnswer(dir, 'a', KEEP_MS, c.read, () => false);
  const second = await keptAnswer(dir, 'a', KEEP_MS, c.read);
  assert.equal(second.n, 2);
  second.list.push('changed');
  const third = await keptAnswer(dir, 'a', KEEP_MS, c.read);
  assert.deepEqual(third, { n: 2, list: [] });
  third.list.push('changed');
  assert.deepEqual((await keptAnswer(dir, 'a', KEEP_MS, c.read)).list, []);
  forgetExcept([dir]);
  assert.equal((await keptAnswer(dir, 'a', KEEP_MS, c.read)).n, 2);
  forgetExcept([]);
  assert.equal((await keptAnswer(dir, 'a', KEEP_MS, c.read)).n, 3);
});

/** `getState` and `peekState` cut out of server.js, with a made-up `buildState`. */
function loadServer() {
  const src = readFileSync(new URL('../server.js', import.meta.url), 'utf8');
  const cut = (name) => src.slice(src.indexOf(`function ${name}(`), src.indexOf('\n}\n', src.indexOf(`function ${name}(`)) + 2);
  const builds = [];
  const buildState = (opt) => new Promise((done) => builds.push({ ...opt, done: () => done({ generatedAt: Date.now(), full: opt.watched }) }));
  const api = new Function('buildState', 'clients', 'STALE_MS', 'tidy', 'broadcast',
    `let cache = null, building = null, cacheFull = false, buildingFull = false;\n${cut('getState')}\n${cut('peekState')}\nreturn { getState, peekState };`,
  )(buildState, new Set(), 1500, () => {}, () => {});
  return { ...api, builds };
}
const settle = () => new Promise((r) => setTimeout(r, 5));

test('somebody who looks never gets the kept answers for good', async () => {
  const s = loadServer();
  const first = s.getState({ watched: false });
  const looked = s.getState({ watched: true }); // while the quiet scan runs
  assert.equal(s.builds.length, 1);
  s.builds[0].done();
  assert.equal((await first).full, false);
  await settle();
  assert.deepEqual(s.builds.map((b) => b.watched), [false, true]);
  s.builds[1].done();
  assert.equal((await looked).full, true);
  assert.equal((await s.getState({ watched: true })).full, true);
  assert.equal(s.builds.length, 2, 'a fresh full state serves both kinds');

  const q = loadServer();
  const quiet = q.getState({ watched: false });
  q.builds[0].done();
  await quiet;
  assert.equal(q.peekState({ watched: true }).full, false, 'shown at once');
  assert.equal(q.builds.length, 2, 'and a full one is on its way, however new the quiet one is');
  assert.equal(q.builds[1].watched, true);
  q.builds[1].done();
});
