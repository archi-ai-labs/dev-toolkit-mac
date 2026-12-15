/**
 * Hàng lượt gọi, xếp theo cột cho gọn.
 *
 * Server giữ vài chục nghìn hàng của `usage.js` suốt ngày nhưng chỉ đọc tới khi cộng lại.
 * Để dạng đối tượng thì mỗi hàng tốn khoảng 250 byte; xếp cột còn chừng 120. Lúc cộng thì
 * `unpack` dựng lại đúng hàng ban đầu, dùng xong là bỏ.
 */
const NUMS = ['inTok', 'out', 'cw', 'cw5', 'cw1', 'cr'];
const TEXTS = ['day', 'model', 'speed', 'cwd', 'entry', 'session', 'mcp', 'skill', 'plugin'];

/** Bảng chữ dùng chung cho mọi file: vài trăm giá trị lặp lại hàng chục nghìn lần. */
const words = [null];
const wordAt = new Map([[null, 0]]);
function indexOf(v) {
  let i = wordAt.get(v);
  if (i === undefined) {
    i = words.push(v) - 1;
    wordAt.set(v, i);
  }
  return i;
}

export function pack(rows) {
  const n = rows.length;
  const nums = new Float64Array(n * NUMS.length);
  const texts = new Uint32Array(n * TEXTS.length);
  const at = new Float64Array(n);
  const side = new Uint8Array(n);
  const oddTs = new Map(); // mốc giờ không viết đúng dạng ISO chuẩn: giữ nguyên chữ
  rows.forEach((r, i) => {
    NUMS.forEach((k, j) => { nums[i * NUMS.length + j] = r[k]; });
    TEXTS.forEach((k, j) => { texts[i * TEXTS.length + j] = indexOf(r[k]); });
    const ms = r.ts == null ? NaN : Date.parse(r.ts);
    at[i] = ms;
    if (Number.isNaN(ms) || new Date(ms).toISOString() !== r.ts) oddTs.set(i, r.ts);
    side[i] = r.side ? 1 : 0;
  });
  return { n, ids: Buffer.from(JSON.stringify(rows.map((r) => r.id))), nums, texts, at, side, oddTs };
}

export function unpack({ n, ids, nums, texts, at, side, oddTs }) {
  const names = JSON.parse(ids.toString());
  const out = new Array(n);
  for (let i = 0; i < n; i += 1) {
    const a = i * NUMS.length;
    const b = i * TEXTS.length;
    out[i] = {
      id: names[i],
      ts: oddTs.has(i) ? oddTs.get(i) : new Date(at[i]).toISOString(),
      day: words[texts[b]],
      model: words[texts[b + 1]],
      speed: words[texts[b + 2]],
      inTok: nums[a],
      out: nums[a + 1],
      cw: nums[a + 2],
      cw5: nums[a + 3],
      cw1: nums[a + 4],
      cr: nums[a + 5],
      cwd: words[texts[b + 3]],
      entry: words[texts[b + 4]],
      session: words[texts[b + 5]],
      side: side[i] === 1,
      mcp: words[texts[b + 6]],
      skill: words[texts[b + 7]],
      plugin: words[texts[b + 8]],
    };
  }
  return out;
}
