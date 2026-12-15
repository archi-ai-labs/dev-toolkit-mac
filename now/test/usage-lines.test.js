import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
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
