import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { tmpPath, writeAtomic, writeAtomicSync } from '../src/lib/atomic.js';

const dir = () => fs.mkdtemp(path.join(os.tmpdir(), 'atomic-'));

test('mỗi lượt ghi có tên file tạm riêng, nằm cạnh file đích và mang theo pid', () => {
  const a = tmpPath('/tmp/x/so.json');
  const b = tmpPath('/tmp/x/so.json');
  assert.notEqual(a, b);
  assert.ok(a.startsWith('/tmp/x/so.json.'), 'khác thư mục thì rename có thể phải qua thiết bị khác');
  assert.ok(a.includes(`.${process.pid}.`), 'thiếu pid thì hai tiến trình vẫn đụng nhau');
});

test('hai mươi lượt ghi chồng nhau đều xong, tự tạo thư mục, không để lại file tạm', async () => {
  const file = path.join(await dir(), 'moi', 'so.json');
  await Promise.all(Array.from({ length: 20 }, (_, i) => writeAtomic(file, `{"n":${i}}`)));
  assert.ok(JSON.parse(await fs.readFile(file, 'utf8')).n >= 0);
  assert.deepEqual(await fs.readdir(path.dirname(file)), ['so.json']);
});

test('ghi hỏng thì báo lỗi và dọn file tạm, cả bản đồng bộ', async () => {
  const d = await dir();
  await fs.mkdir(path.join(d, 'so.json')); // đích là thư mục: rename phải hỏng
  await assert.rejects(writeAtomic(path.join(d, 'so.json'), '{}'));
  assert.throws(() => writeAtomicSync(path.join(d, 'so.json'), '{}'));
  assert.deepEqual(await fs.readdir(d), ['so.json']);
});
