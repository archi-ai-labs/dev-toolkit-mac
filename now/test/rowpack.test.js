import test from 'node:test';
import assert from 'node:assert/strict';
import { pack, unpack } from '../src/collect/rowpack.js';

const row = (over = {}) => ({
  id: 'req_1', ts: '2026-12-15T10:00:00.123Z', day: '2026-12-15', model: 'claude-haiku-4-5', speed: 'standard',
  inTok: 1, out: 2, cw: 3, cw5: 4, cw1: 5, cr: 6_000_000_000, cwd: '/x/dự án', entry: 'cli', session: 's1',
  side: false, mcp: null, skill: null, plugin: null, ...over,
});

test('gói rồi mở ra đúng hàng cũ, kể cả ô trống và mốc giờ lạ', () => {
  const rows = [
    row(),
    row({ id: 'req_"2"', side: true, mcp: 'kb', cwd: null, session: null }),
    row({ id: 'r3', ts: null, day: null }),
    row({ id: 'r4', ts: '2026-12-15T10:00:00Z' }),
    row({ id: 'r5', ts: 'hỏng', day: null }),
  ];
  assert.deepEqual(unpack(pack(rows)), rows);
  assert.deepEqual(unpack(pack([])), []);
});
