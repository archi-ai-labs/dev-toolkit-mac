import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { readUsageLines } from '../src/collect/usage.js';

test('đọc theo khúc: dòng dài hơn một khúc, chữ có dấu ở chỗ cắt, dòng cụt ở đuôi', async () => {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'usage-lines-'));
  const file = path.join(dir, 'a.jsonl');
  const long = `{"usage":"${'ệ'.repeat(900_000)}"}`; // 2,7 MB, khúc là 1 MB
  const whole = ['{"user":"bỏ qua"}', '{"usage":1}', long, '', '{"usage":2}'].join('\n') + '\n';
  await fs.writeFile(file, `${whole}{"usage":3`);
  const size = (await fs.stat(file)).size;
  const got = [];
  const used = await readUsageLines(file, 0, size, (l) => got.push(l));
  assert.deepEqual(got, ['{"usage":1}', long, '{"usage":2}']);
  assert.equal(used, Buffer.byteLength(whole));

  await fs.appendFile(file, '}\n');
  const more = [];
  const next = await readUsageLines(file, used, (await fs.stat(file)).size, (l) => more.push(l));
  assert.deepEqual(more, ['{"usage":3}']);
  assert.equal(used + next, (await fs.stat(file)).size);
  await fs.rm(dir, { recursive: true });
});

test('lượt gọi ghi nhiều dòng trong một file chỉ giữ một hàng, vẫn đếm đủ số dòng trùng', async () => {
  const home = await fs.mkdtemp(path.join(os.tmpdir(), 'usage-repeat-'));
  const dir = path.join(home, '.claude', 'projects', 'p');
  await fs.mkdir(dir, { recursive: true });
  const line = (id, out) => `${JSON.stringify({ type: 'assistant', requestId: id, timestamp: new Date().toISOString(), sessionId: 's', message: { model: 'claude-haiku-4-5', usage: { output_tokens: out } } })}\n`;
  await fs.writeFile(path.join(dir, 'a.jsonl'), line('r1', 5) + line('r1', 5) + line('r2', 7));
  await fs.writeFile(path.join(dir, 'b.jsonl'), line('r1', 5));
  const script = `
    import fs from 'node:fs/promises';
    const { collectUsage } = await import(${JSON.stringify(new URL('../src/collect/usage.js', import.meta.url).href)});
    const a = await collectUsage();
    await fs.appendFile(${JSON.stringify(path.join(dir, 'a.jsonl'))}, ${JSON.stringify(line('r2', 7) + line('r3', 1))});
    const b = await collectUsage();
    console.log(JSON.stringify([a, b].map((u) => [u.requests, u.duplicates, u.all.out])));`;
  const { stdout } = await promisify(execFile)(process.execPath, ['--input-type=module', '-e', script], {
    env: { ...process.env, HOME: home, NOW_DATA_DIR: path.join(home, 'data') },
  });
  assert.deepEqual(JSON.parse(stdout), [[2, 2, 12], [3, 3, 13]]);
  await fs.rm(home, { recursive: true });
});

test('a kept answer will do while nobody looks; whoever looks, and a new quota window, gets a new count', async (t) => {
  const home = await fs.mkdtemp(path.join(os.tmpdir(), 'usage-kept-'));
  t.after(() => fs.rm(home, { recursive: true }));
  const dir = path.join(home, '.claude', 'projects', 'p');
  await fs.mkdir(dir, { recursive: true });
  const file = path.join(dir, 'a.jsonl');
  const line = (id) => `${JSON.stringify({ type: 'assistant', requestId: id, timestamp: new Date().toISOString(), sessionId: 's', message: { model: 'claude-haiku-4-5', usage: { output_tokens: 1 } } })}\n`;
  await fs.writeFile(file, line('r1'));
  const script = `
    import fs from 'node:fs/promises';
    const { collectUsage } = await import(${JSON.stringify(new URL('../src/collect/usage.js', import.meta.url).href)});
    const add = (l) => fs.appendFile(${JSON.stringify(file)}, l);
    const windows = [{ key: 'five', startMs: 1 }], maxAge = 60_000, out = [];
    const ask = async (o) => out.push((await collectUsage(o)).requests);
    await ask({ maxAge });                                              // nothing kept yet
    await add(${JSON.stringify(line('r2'))}); await ask({ maxAge });    // nobody looks
    await ask({});                                                      // somebody looks
    await add(${JSON.stringify(line('r3'))}); await ask({ maxAge });    // the fresh one is the one kept
    await ask({ maxAge, windows });                                     // a new quota window
    console.log(JSON.stringify(out));`;
  const { stdout } = await promisify(execFile)(process.execPath, ['--input-type=module', '-e', script], {
    env: { ...process.env, HOME: home, NOW_DATA_DIR: path.join(home, 'data') },
  });
  assert.deepEqual(JSON.parse(stdout), [1, 1, 2, 2, 3]);
});
