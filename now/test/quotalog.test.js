import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import {
  bumpCycles,
  bumpWindows,
  collapseRolling,
  cyclesOf,
  packCycles,
  readCycles,
  trailOf,
  trimCycles,
  windowsIn,
  writeCycles,
} from '../src/collect/quotalog.js';

/**
 * Sổ hạn mức theo chu kỳ.
 *
 * Đây là sổ duy nhất trong dashboard mà một lỗi ghi KHÔNG sửa được sau: endpoint chỉ trả
 * trạng thái hiện tại, nên chu kỳ nào ghi sai hay ghi thiếu thì không có nguồn nào dựng
 * lại. Vì vậy test ở đây bám vào ba thứ dễ sai và đắt nhất: khoá chu kỳ (khoá lẫn là gộp
 * hai chu kỳ thành một), phép MAX của đỉnh, và độ phủ (`watchedTo`) — cái quyết định một
 * con số được lên hình hay bị đánh dấu là chưa đủ tin.
 */

const H = 3600_000;
const FIVE = 5 * H;
const SEVEN = 7 * 86400_000;

/** Một lượt đọc hạn mức, đúng hình dạng mà `parseApiQuota` trả về. */
const reading = (at, { used, resetsAt, windowMs = FIVE, seven = null } = {}) => ({
  ok: true,
  at,
  fiveHour: { used, resetsAt, windowMs },
  sevenDay: seven ? { used: seven.used, resetsAt: seven.resetsAt, windowMs: SEVEN } : null,
  scoped: [],
});

/* ── Nhập sổ ────────────────────────────────────────────────────────────────── */

test('chu kỳ khoá bằng MỐC RESET, nên nhiều lượt đọc gộp vào một hàng', () => {
  const reset = 100 * H;
  let m = new Map();
  m = bumpCycles(m, reading(96 * H, { used: 10, resetsAt: reset }));
  m = bumpCycles(m, reading(98 * H, { used: 30, resetsAt: reset }));
  assert.equal(m.size, 1, 'hai lượt đọc cùng chu kỳ không được thành hai hàng');
  assert.equal([...m.values()][0].samples, 2);
});

test('mốc reset giật ở phần lẻ giây vẫn là MỘT chu kỳ', () => {
  // Ca thật, đo trên máy này: endpoint sinh lại phần micro-giây ở mỗi lượt gọi, nên cùng
  // một mốc 16:30:00 trả về `.556746` rồi `.399430`. Khoá bằng mili-giây thô thì mỗi hai
  // phút sinh một "chu kỳ" mới, `samples` luôn bằng 1, và chart vẽ ra một cột cho mỗi lượt
  // ĐỌC thay vì mỗi chu kỳ. Đây là lỗi đã xảy ra, không phải lỗi giả định.
  const wall = Date.UTC(2026, 6, 26, 16, 30, 0);
  let m = new Map();
  m = bumpCycles(m, reading(wall - 3 * H, { used: 8, resetsAt: wall + 556 }));
  m = bumpCycles(m, reading(wall - 1 * H, { used: 19, resetsAt: wall + 399 }));
  m = bumpCycles(m, reading(wall - 30 * 60_000, { used: 24, resetsAt: wall - 443 }));
  assert.equal(m.size, 1, 'ba lượt đọc cùng một mốc tường phải gộp thành một chu kỳ');
  const c = [...m.values()][0];
  assert.equal(c.samples, 3);
  assert.equal(c.peak, 24);
  assert.equal(c.resetsAt, wall, 'mốc lưu lại phải là mốc đã làm tròn, để khoá và chỗ hiện ra khớp nhau');
});

test('hai chu kỳ 5 giờ thật vẫn tách nhau sau khi làm tròn', () => {
  const wall = Date.UTC(2026, 6, 26, 16, 30, 0);
  let m = new Map();
  m = bumpCycles(m, reading(wall - H, { used: 90, resetsAt: wall + 12 }));
  m = bumpCycles(m, reading(wall + H, { used: 5, resetsAt: wall + FIVE - 88 }));
  assert.equal(m.size, 2, 'làm tròn phút không được gộp hai chu kỳ cách nhau 5 giờ');
});

test('đỉnh lấy MAX — một lượt đọc trả về số thấp hơn không xoá con số đã đúng', () => {
  const reset = 100 * H;
  let m = new Map();
  m = bumpCycles(m, reading(96 * H, { used: 62, resetsAt: reset }));
  m = bumpCycles(m, reading(98 * H, { used: 41, resetsAt: reset }));
  assert.equal([...m.values()][0].peak, 62);
});

test('cùng một ảnh chụp gọi lại nhiều lần không làm phồng số lượt đọc', () => {
  // Nhịp dựng lại trạng thái là 30 giây còn nhịp lấy hạn mức là 2 phút, nên bốn phần năm
  // lượt gọi vào đây mang theo đúng ảnh chụp cũ. `samples` phải đếm ảnh chụp, không đếm
  // lượt quét — nó là mẫu số của mọi câu về độ phủ.
  const r = reading(96 * H, { used: 20, resetsAt: 100 * H });
  let m = new Map();
  m = bumpCycles(m, r);
  const after = bumpCycles(m, r);
  assert.equal(after, m, 'không có gì mới thì phải trả về CHÍNH map cũ — chỗ gọi dựa vào đó để khỏi ghi đĩa');
  assert.equal([...m.values()][0].samples, 1);
});

test('mốc reset đổi = chu kỳ mới, hàng mới, đỉnh không mang sang', () => {
  let m = new Map();
  m = bumpCycles(m, reading(96 * H, { used: 90, resetsAt: 100 * H }));
  m = bumpCycles(m, reading(101 * H, { used: 4, resetsAt: 105 * H }));
  assert.equal(m.size, 2);
  const peaks = [...m.values()].map((c) => c.peak).sort((a, b) => a - b);
  assert.deepEqual(peaks, [4, 90], 'đỉnh 90 của chu kỳ cũ không được rơi sang chu kỳ mới');
});

test('hai loại cửa sổ cùng lúc thành hai hàng riêng, không lẫn khoá', () => {
  let m = new Map();
  m = bumpCycles(m, reading(96 * H, { used: 20, resetsAt: 100 * H, seven: { used: 55, resetsAt: 200 * H } }));
  assert.equal(m.size, 2);
  assert.deepEqual([...m.values()].map((c) => c.kind).sort(), ['five', 'seven']);
});

test('cửa sổ không có mốc reset bị bỏ — không bịa khoá theo thời gian đọc', () => {
  // Bịa khoá thì mỗi lượt đọc thành một "chu kỳ" riêng, và sổ đầy hàng rác trong một ngày.
  const m = bumpCycles(new Map(), reading(96 * H, { used: 20, resetsAt: null }));
  assert.equal(m.size, 0);
});

test('lượt đọc hỏng không chạm vào sổ', () => {
  const m = new Map();
  assert.equal(bumpCycles(m, { ok: false, reason: 'no-auth' }), m);
  assert.equal(bumpCycles(m, { ok: true }), m, 'thiếu `at` thì không biết ảnh chụp này mới hay cũ');
  assert.equal(bumpCycles(m, null), m);
});

test('windowsIn gắn tên model vào hạn mức tuần theo model', () => {
  const kinds = windowsIn({
    fiveHour: { used: 1 },
    sevenDay: null,
    scoped: [{ used: 2, model: 'Opus 4.8' }, { used: 3, model: null }],
  }).map((x) => x.kind);
  assert.deepEqual(kinds, ['five', 'm:Opus 4.8', 'm:?']);
});

/* ── Đọc ra ─────────────────────────────────────────────────────────────────── */

const cycle = (over) => ({ kind: 'five', windowMs: FIVE, samples: 5, firstAt: 0, ...over });

test('chỉ chu kỳ ĐÃ CHỐT được đọc ra — chu kỳ đang chạy có thẻ riêng ở đầu màn', () => {
  const now = 100 * H;
  const m = new Map([
    ['five|' + 99 * H, cycle({ resetsAt: 99 * H, peak: 30, lastAt: 99 * H })],
    ['five|' + 104 * H, cycle({ resetsAt: 104 * H, peak: 12, lastAt: now })],
  ]);
  const out = cyclesOf(m, now);
  assert.equal(out.cycles.length, 1);
  assert.equal(out.cycles[0].resetsAt, 99 * H);
});

test('bỏ phí là phần bù của đỉnh', () => {
  const now = 100 * H;
  const m = new Map([['five|' + 99 * H, cycle({ resetsAt: 99 * H, peak: 22, lastAt: 99 * H })]]);
  assert.equal(cyclesOf(m, now).cycles[0].waste, 78);
});

test('độ phủ suy từ MỐC THỜI GIAN của lượt đọc cuối, không từ `now`', () => {
  // Đây là chỗ dễ sai nhất cả module: lấy `elapsedFrac` của lượt đọc thì một chu kỳ chỉ
  // được nhìn mười phút đầu vẫn ra 1 sau khi nó đã trôi qua — tự nhận đã theo trọn.
  const reset = 100 * H;
  const now = 200 * H; // rất lâu sau khi chu kỳ chốt
  const watchedEarly = new Map([['five|' + reset, cycle({ resetsAt: reset, peak: 9, lastAt: reset - 4 * H })]]);
  const watchedLate = new Map([['five|' + reset, cycle({ resetsAt: reset, peak: 9, lastAt: reset - 6 * 60_000 })]]);

  const a = cyclesOf(watchedEarly, now).cycles[0];
  const b = cyclesOf(watchedLate, now).cycles[0];
  assert.ok(Math.abs(a.watchedTo - 0.2) < 1e-9, `theo 1 trong 5 giờ → 0,2; đang là ${a.watchedTo}`);
  assert.equal(a.partial, true, 'theo được một phần năm cửa sổ thì đỉnh không đủ tin');
  assert.ok(b.watchedTo > 0.97);
  assert.equal(b.partial, false, 'theo tới sát mốc reset thì đỉnh đủ tin');
});

test('nhịp lấy số 2 phút không được làm MỌI chu kỳ bị đánh dấu là thiếu', () => {
  const reset = 100 * H;
  const m = new Map([['five|' + reset, cycle({ resetsAt: reset, peak: 50, lastAt: reset - 2 * 60_000 })]]);
  assert.equal(cyclesOf(m, reset + H).cycles[0].partial, false);
});

test('chu kỳ không biết độ dài cửa sổ thì bị đánh dấu thiếu, không đoán bừa', () => {
  const m = new Map([['five|' + 99 * H, cycle({ resetsAt: 99 * H, windowMs: null, peak: 40, lastAt: 99 * H })]]);
  const out = cyclesOf(m, 100 * H).cycles[0];
  assert.equal(out.watchedTo, null);
  assert.equal(out.partial, true);
});

test('xếp theo thời gian tăng dần, và đếm riêng phần đủ tin', () => {
  const now = 200 * H;
  const m = new Map([
    ['five|' + 99 * H, cycle({ resetsAt: 99 * H, peak: 30, lastAt: 99 * H })],
    ['five|' + 94 * H, cycle({ resetsAt: 94 * H, peak: 40, lastAt: 90 * H })], // theo hụt
    ['five|' + 104 * H, cycle({ resetsAt: 104 * H, peak: 50, lastAt: 104 * H })],
  ]);
  const out = cyclesOf(m, now);
  assert.deepEqual(
    out.cycles.map((c) => c.resetsAt / H),
    [94, 99, 104],
  );
  assert.equal(out.solid, 2, 'chu kỳ theo hụt không được đếm vào phần đủ tin');
  assert.deepEqual(out.kinds, ['five']);
});

/* ── Cắt sổ ─────────────────────────────────────────────────────────────────── */

test('cắt RIÊNG từng loại cửa sổ — khung 5 giờ không được đẩy khung 7 ngày ra', () => {
  // Khung 5 giờ chốt ~4 lần/ngày, khung 7 ngày 1 lần/tuần. Cắt chung một hạn mức thì chu
  // kỳ tuần bị đẩy ra chỉ sau vài tuần, mà nó là thứ chờ lâu nhất mới có.
  const m = new Map();
  for (let i = 0; i < 10; i++) m.set(`five|${i}`, cycle({ resetsAt: i * FIVE + 1, peak: 10, lastAt: 0 }));
  m.set('seven|x', cycle({ kind: 'seven', resetsAt: 1, peak: 90, lastAt: 0 }));

  const out = trimCycles(m, 3, 1e12);
  assert.equal([...out.values()].filter((c) => c.kind === 'five').length, 3);
  assert.equal([...out.values()].filter((c) => c.kind === 'seven').length, 1, 'chu kỳ tuần phải sống sót');
});

test('cắt giữ chu kỳ MỚI nhất, bỏ chu kỳ cũ nhất', () => {
  const m = new Map();
  for (const i of [1, 2, 3, 4]) m.set(`five|${i}`, cycle({ resetsAt: i * H, peak: i, lastAt: 0 }));
  const kept = [...trimCycles(m, 2, 1e12).values()].map((c) => c.resetsAt / H).sort((a, b) => a - b);
  assert.deepEqual(kept, [3, 4]);
});

test('chu kỳ ĐANG CHẠY không bao giờ bị cắt — nó chưa chốt và vẫn đang được ghi thêm', () => {
  const now = 100 * H;
  const m = new Map();
  for (const i of [1, 2, 3]) m.set(`five|${i}`, cycle({ resetsAt: i * H, peak: i, lastAt: 0 }));
  m.set('five|live', cycle({ resetsAt: now + H, peak: 5, lastAt: now }));
  const out = trimCycles(m, 1, now);
  assert.ok(out.has('five|live'), 'cắt mất chu kỳ đang chạy là mất luôn đỉnh đang gom');
  assert.equal(out.size, 2);
});

/* ── Cửa sổ lăn ─────────────────────────────────────────────────────────────── */

/**
 * Ca thật, đo ngày 8/8 trên `ag-cycles.json`: 919 bản ghi, trong đó `gemini-5h` có 179 cái
 * mà CẢ 179 đều `peak=0, samples=1`, và mốc reset trôi 15,5 giờ trong đúng 15,5 giờ thực
 * tế. `resetTime` của mấy bucket ấy nghĩa là "lúc phần dùng cũ nhất hết hạn" — nó bò theo
 * đồng hồ, nên khoá sổ bằng nó là mỗi lượt đọc một chu kỳ.
 *
 * `trimCycles` không đỡ được vì chu kỳ đang chạy được MIỄN CẮT, mà cửa sổ lăn thì mốc reset
 * vĩnh viễn ở tương lai — sổ phồng vô hạn.
 */

/** Một lượt đọc AG đã bóc, đúng hình dạng `agCycleWindows` trả ra. */
const agWin = (kind, resetsAt, used, windowMs) => [{ kind, resetsAt, windowMs, used }];

test('cửa sổ lăn: mốc reset bò theo đồng hồ vẫn là MỘT chu kỳ, không phải N', () => {
  const WEEK = 7 * 86400_000;
  let m = new Map();
  // Mười lượt đọc cách nhau 5 phút; mỗi lượt mốc reset cũng tiến đúng 5 phút.
  for (let i = 0; i < 10; i++) {
    const at = 1000 * H + i * 5 * 60_000;
    m = bumpWindows(m, at, agWin('3p-weekly', at + WEEK, 40 + i, WEEK));
  }
  assert.equal(m.size, 1, 'mười lượt đọc của một cửa sổ đang lăn phải nằm chung một hàng');
  const [c] = [...m.values()];
  assert.equal(c.samples, 10);
  assert.equal(c.peak, 49, 'đỉnh vẫn là MAX qua cả mười lượt');
  assert.equal(c.rolling, true, 'phải tự khai là cửa sổ lăn');
});

test('reset THẬT vẫn mở chu kỳ mới — mốc nhảy cả cửa sổ trong khi đồng hồ mới nhích', () => {
  let m = new Map();
  const t0 = 1000 * H;
  m = bumpWindows(m, t0, agWin('five', t0 + FIVE, 80, FIVE));
  // Năm phút sau, mốc reset nhảy thêm trọn 5 giờ: chu kỳ cũ vừa chốt.
  const t1 = t0 + 5 * 60_000;
  m = bumpWindows(m, t1, agWin('five', t1 + FIVE + FIVE - 5 * 60_000, 3, FIVE));
  assert.equal(m.size, 2, 'gộp hai chu kỳ thật là mất một đỉnh vĩnh viễn');
});

test('mốc reset ĐỨNG YÊN đi đường cũ, không bị bắt nhầm thành cửa sổ lăn', () => {
  let m = new Map();
  const t0 = 1000 * H;
  const reset = t0 + FIVE;
  for (let i = 0; i < 5; i++) m = bumpWindows(m, t0 + i * 60_000, agWin('five', reset + i * 137, 10 + i, FIVE));
  assert.equal(m.size, 1);
  assert.equal([...m.values()][0].rolling, undefined, 'cửa sổ cố định không được mang cờ lăn');
});

test('máy ngủ đúng bằng độ dài cửa sổ không được đọc nhầm thành lăn', () => {
  // drift ≈ elapsed ≈ windowMs — trùng hợp duy nhất qua được phép so, nên có chặn riêng.
  let m = new Map();
  const t0 = 1000 * H;
  m = bumpWindows(m, t0, agWin('five', t0 + FIVE, 90, FIVE));
  m = bumpWindows(m, t0 + FIVE, agWin('five', t0 + FIVE + FIVE, 20, FIVE));
  assert.equal(m.size, 2, 'một lần reset thật đã xảy ra trong lúc ngủ — không được gộp');
});

test('collapseRolling gộp sổ cũ, và LUỸ ĐẲNG', () => {
  const WEEK = 7 * 86400_000;
  const m = new Map();
  for (let i = 0; i < 20; i++) {
    const at = 1000 * H + i * 5 * 60_000;
    m.set(
      `3p-weekly|${at + WEEK}`,
      cycle({ resetsAt: at + WEEK, peak: i, samples: 1, firstAt: at, lastAt: at, windowMs: WEEK, kind: '3p-weekly' }),
    );
  }
  const once = collapseRolling(m);
  assert.equal(once.cycles.size, 1);
  assert.equal(once.merged, 19);
  assert.equal([...once.cycles.values()][0].peak, 19, 'đỉnh phải là MAX của cả nhóm');
  assert.equal([...once.cycles.values()][0].firstAt, 1000 * H, 'firstAt giữ mốc SỚM nhất — `openedAtOf` đọc nó');
  assert.equal([...once.cycles.values()][0].samples, 20, 'samples phải cộng dồn');

  const twice = collapseRolling(once.cycles);
  assert.equal(twice.merged, 0, 'chạy lần hai không được đổi gì — nó chạy ở MỌI lần mở sổ');
  assert.equal(twice.cycles.size, 1);
});

test('collapseRolling KHÔNG đụng chu kỳ cố định — đây là ca đối chứng của cả luật', () => {
  // Ứng với `gemini-weekly` trên sổ thật: 3 chu kỳ, cách nhau đúng 168 giờ, giữ nguyên 3.
  const WEEK = 7 * 86400_000;
  const m = new Map();
  for (const i of [1, 2, 3]) {
    const at = 1000 * H + i * WEEK;
    m.set(`gemini-weekly|${at}`, cycle({ resetsAt: at, peak: 50 + i, firstAt: at - WEEK, lastAt: at - 60_000, windowMs: WEEK, kind: 'gemini-weekly' }));
  }
  const { cycles, merged } = collapseRolling(m);
  assert.equal(merged, 0);
  assert.equal(cycles.size, 3);
});

test('cửa sổ lăn không bao giờ lên danh sách chu kỳ ĐÃ CHỐT', () => {
  const now = 2000 * H;
  const m = new Map();
  m.set('a', cycle({ resetsAt: now - H, peak: 90, lastAt: now - H, windowMs: FIVE }));
  m.set('b', cycle({ resetsAt: now - H, peak: 0, lastAt: now - H, windowMs: FIVE, rolling: true }));
  const out = cyclesOf(m, now);
  assert.equal(out.cycles.length, 1, 'chốt được thì mới có chỗ trong bảng chu kỳ đã chốt');
  assert.equal(out.cycles[0].used, 90);
});

/* ── Vệt mẫu ────────────────────────────────────────────────────────────────── */

test('vệt gom theo ô 15 phút và chỉ giữ 49 giờ — sổ không phồng theo nhịp đọc 2 phút', () => {
  let m = new Map();
  const t0 = 1000 * H;
  // 12 lượt đọc cách nhau 2 phút = 24 phút ⇒ rơi vào tối đa 3 ô 15 phút.
  for (let i = 0; i < 12; i++) m = bumpWindows(m, t0 + i * 2 * 60_000, [{ kind: 'five', resetsAt: t0 + FIVE, windowMs: FIVE, used: i }]);
  const [c] = [...m.values()];
  assert.ok(c.trail.length <= 3, `24 phút đọc dày phải nằm gọn trong ≤3 ô, nhận ${c.trail.length}`);
  assert.equal(c.samples, 12, 'gom vệt không được ăn vào số lượt đọc');
  assert.equal(c.trail[0].used, 0, 'mỗi ô giữ mẫu ĐẦU — mẫu cũ là mốc so vận tốc');
});

test('mẫu quá 49 giờ rời khỏi vệt — cửa sổ lăn không được tích vệt vô hạn', () => {
  const WEEK = 7 * 86400_000;
  let m = new Map();
  const t0 = 1000 * H;
  // Cửa sổ lăn: 60 giờ đọc, mỗi giờ một lượt, mốc reset bò theo đồng hồ.
  for (let i = 0; i <= 60; i++) m = bumpWindows(m, t0 + i * H, [{ kind: '3p-weekly', resetsAt: t0 + i * H + WEEK, windowMs: WEEK, used: i }]);
  assert.equal(m.size, 1, 'vẫn là MỘT bản ghi lăn');
  const [c] = [...m.values()];
  const spanH = (c.trail[c.trail.length - 1].at - c.trail[0].at) / H;
  assert.ok(spanH <= 49, `vệt phải tự cắt về ≤49 giờ, đang trải ${spanH} giờ`);
});

test('trailOf trả vệt của bản ghi MỚI nhất trong loại — không phải của chu kỳ đã chốt', () => {
  let m = new Map();
  const t0 = 1000 * H;
  m = bumpWindows(m, t0, [{ kind: 'five', resetsAt: t0 + FIVE, windowMs: FIVE, used: 80 }]);
  // Chu kỳ mới, 5 phút sau reset thật.
  const t1 = t0 + FIVE + 5 * 60_000;
  m = bumpWindows(m, t1, [{ kind: 'five', resetsAt: t1 + FIVE, windowMs: FIVE, used: 3 }]);
  const trail = trailOf(m, 'five');
  assert.equal(trail.length, 1);
  assert.equal(trail[0].used, 3, 'phải là vệt của chu kỳ đang chạy');
  assert.equal(trailOf(m, 'khong-co'), null);
  assert.equal(trailOf(null, 'five'), null, 'sổ hỏng thì trả null, không ném');
});

test('packCycles: bản ghi đã chốt rụng vệt, bản đang chạy và bản lăn giữ vệt', () => {
  const now = 2000 * H;
  const m = new Map([
    ['đã chốt', cycle({ resetsAt: now - H, peak: 90, lastAt: now - H, trail: [{ at: now - 2 * H, used: 1 }] })],
    ['đang chạy', cycle({ resetsAt: now + H, peak: 10, lastAt: now, trail: [{ at: now - H, used: 5 }] })],
    ['lăn', cycle({ resetsAt: now - H, peak: 0, lastAt: now, rolling: true, trail: [{ at: now - H, used: 2 }] })],
  ]);
  const packed = packCycles(m, now);
  assert.equal(JSON.stringify(packed['đã chốt']).includes('trail'), false, 'chốt rồi thì vệt không còn việc');
  assert.equal(packed['đang chạy'].trail.length, 1);
  assert.equal(packed['lăn'].trail.length, 1, 'cửa sổ lăn không bao giờ chốt nên vệt phải ở lại');
});

/* ── Ảnh chụp lặp trên cửa sổ lăn ────────────────────────────────────────────── */

test('cùng một ảnh chụp gấp nhiều lượt vào cửa sổ LĂN không đẻ thêm khoá', () => {
  // Nhịp production: hạn mức AG fetch 5 phút một lần, sổ được gấp 30 giây một lần, và cả
  // mười lượt gấp của một ảnh chụp mang đúng một `at`. Lượt đầu gộp vào cửa sổ lăn dưới
  // khoá CŨ, nên khoá `kind|resetsAt` vẫn trống; lượt thứ hai không khớp `rollsWith` nữa
  // (`elapsed` bằng 0) và trước khi sửa thì nó mở một khoá mới `samples: 1`. Sáu lượt fetch
  // ra sáu khoá: một khoá gộp cộng năm khoá rác.
  const WEEK = 7 * 86400_000;
  let m = new Map();
  for (let f = 0; f < 6; f++) {
    const at = 1000 * H + f * 5 * 60_000;
    for (let i = 0; i < 10; i++) m = bumpWindows(m, at, agWin('3p-weekly', at + WEEK, 40 + f, WEEK));
  }
  assert.equal(m.size, 1, 'sáu ảnh chụp của một cửa sổ đang lăn phải nằm chung một hàng');
  const [c] = [...m.values()];
  assert.equal(c.samples, 6, 'samples đếm ảnh chụp, không đếm lượt gấp sổ');
  assert.equal(c.peak, 45);
  assert.equal(c.rolling, true);
});

test('ảnh chụp lặp không đè lên bản ghi đã gộp — đỉnh và vệt giữ nguyên', () => {
  const WEEK = 7 * 86400_000;
  const t0 = 1000 * H;
  const t1 = t0 + 5 * 60_000;
  let m = bumpWindows(new Map(), t0, agWin('3p-weekly', t0 + WEEK, 70, WEEK));
  m = bumpWindows(m, t1, agWin('3p-weekly', t1 + WEEK, 88, WEEK));
  const after = bumpWindows(m, t1, agWin('3p-weekly', t1 + WEEK, 88, WEEK));
  assert.equal(after, m, 'không có gì mới thì phải trả về CHÍNH map cũ, để khỏi ghi đĩa');
  const [c] = [...m.values()];
  assert.equal(c.peak, 88);
  assert.equal(c.trail.length, 1, 'hai ảnh chụp cách nhau 5 phút nằm chung một ô vệt');
});

test('ảnh chụp mới thật vẫn mở chu kỳ mới dù lượt gấp trước đã lăn', () => {
  // Chốt chống-lặp chỉ được ăn ca `at` KHÔNG tiến. Một reset thật tới cùng ảnh chụp mới,
  // tức `at` lớn hơn, nên nó phải đi lọt.
  const t0 = 1000 * H;
  const t1 = t0 + 5 * 60_000;
  const t2 = t1 + 5 * 60_000;
  let m = bumpWindows(new Map(), t0, agWin('3p-5h', t0 + FIVE, 95, FIVE));
  m = bumpWindows(m, t1, agWin('3p-5h', t1 + FIVE, 97, FIVE)); // lăn, gộp vào khoá cũ
  m = bumpWindows(m, t1, agWin('3p-5h', t1 + FIVE, 97, FIVE)); // lượt gấp lặp, bị bỏ
  m = bumpWindows(m, t2, agWin('3p-5h', t2 + FIVE + FIVE, 4, FIVE)); // reset thật
  assert.equal(m.size, 2, 'mốc reset nhảy trọn một cửa sổ là chu kỳ mới, không được nuốt');
});

test('ảnh chụp về TRỄ kèm mốc reset lạ vẫn bị bỏ, không mở khoá mới', () => {
  // `at` NHỎ HƠN hẳn `lastAt` là ca đồng hồ bị NTP kéo lùi, hoặc một lượt fetch cũ về sau
  // lượt mới. Nó tới cùng một `resetsAt` chưa từng thấy, nên trông y hệt một chu kỳ mới.
  // Hành vi muốn có là BỎ QUA: một ảnh chụp không mang thông tin mới thì không được đẻ ra
  // một hàng, còn `peak` thật của cửa sổ đang chạy đã nằm sẵn trong hàng cũ.
  const t0 = 1000 * H;
  const t1 = t0 + 5 * 60_000;
  const m = bumpWindows(new Map(), t1, agWin('3p-5h', t1 + FIVE, 60, FIVE));
  const after = bumpWindows(m, t0, agWin('3p-5h', t0 + 2 * FIVE, 3, FIVE));
  assert.equal(after, m, 'không có gì mới thì phải trả về CHÍNH map cũ, để khỏi ghi đĩa');
  assert.equal(m.size, 1, 'ảnh chụp lùi giờ không được mở thêm khoá');
  assert.equal([...m.values()][0].peak, 60, 'đỉnh của hàng cũ phải nguyên vẹn');
});

/* ── Ghi đĩa: hai lượt ghi chồng nhau ────────────────────────────────────────── */

test('hai mươi lượt writeCycles chồng nhau đều xong, không để lại file tạm', async () => {
  // `trackQuota` và `makeTracker` gọi `writeCycles` KHÔNG await, nên các lượt ghi thật sự
  // chồng lên nhau. Với tên tạm dùng chung thì lượt sau `rename` vào cái file lượt trước
  // vừa dời đi và ném `ENOENT`, mà lỗi ấy chỉ chui vào nhánh catch của chỗ gọi nên sổ lặng
  // lẽ tụt lại một ảnh chụp.
  const file = path.join(await fs.mkdtemp(path.join(os.tmpdir(), 'qlog-')), 'ag-cycles.json');
  const at = 1000 * H;
  const m = bumpWindows(new Map(), at, agWin('3p-5h', at + FIVE, 42, FIVE));
  await Promise.all(Array.from({ length: 20 }, (_, i) => writeCycles(m, file, at + i)));
  const back = await readCycles(file);
  assert.equal(back.size, 1, 'sổ đọc lại phải nguyên vẹn sau hai mươi lượt ghi chồng');
  assert.equal([...back.values()][0].peak, 42);
  assert.deepEqual(await fs.readdir(path.dirname(file)), ['ag-cycles.json'], 'không được để lại file tạm');
});
