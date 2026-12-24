import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { badgeOf } from '../src/badge.js';
// Ba mốc ngồi-lâu SUY từ FOCUS_MS. Bài test dưới lấy số phút từ đây chứ không chép tay,
// nên hạ nhịp (90 → 60 phút, 18/8) không làm vỡ một bài nào.
import { REST_STAGE_MIN } from '../public/lib/petmath.js';

/**
 * Mục trên thanh menu là bề mặt DUY NHẤT chạy suốt ngày, nên nó phải nói được cả lúc
 * mọi thứ hỏng — và đó đúng là nhánh trước nay chưa ai chạy thử, vì thử nó nghĩa là bịa
 * cho endpoint của Anthropic chết.
 *
 * Ca đã xảy ra thật (3–4/8): token OAuth trong Keychain hết hạn, `/api/state` biết thừa
 * (`degraded: "token-expired"`), mà thứ người dùng nhìn thấy suốt buổi thì không nói gì
 * cả — mất trọn một phiên đi dò một câu trả lời nằm sẵn trong API.
 */

const NOW = Date.parse('2026-08-04T02:00:00+07:00');

/** Hạn mức đọc được, nhịp tiêu bình thường. */
const healthy = (over = {}) => ({
  quota: {
    ok: true,
    at: NOW,
    ageMs: 30_000,
    stale: false,
    fiveHour: { used: 11, resetsAt: NOW + 3600_000, windowMs: 18000_000, elapsedFrac: 0.7, expired: false },
    sevenDay: { used: 41, resetsAt: NOW + 86400_000, windowMs: 604800_000, elapsedFrac: 0.57, expired: false },
    ...over,
  },
  stats: { awake: 2, hotDecisions: 3 },
});

test('bình thường: hai con số đã tiêu, không kèm lời nhắc nào', () => {
  const b = badgeOf(healthy(), NOW);
  assert.equal(b.quota.text, '11%·41%');
  assert.equal(b.quota.stale, false);
  // Tooltip lúc không hỏng gì không phải chỗ nhét thêm chữ.
  assert.equal(b.quota.note, null);
});

test('token hết hạn: nói ra CÁCH CHỮA, không chỉ nói là hỏng', () => {
  const b = badgeOf(healthy({ degraded: 'token-expired', stale: true }), NOW);
  assert.ok(b.quota.note, 'phải có lời nhắc');
  assert.match(b.quota.note, /Claude Code/, 'lời nhắc phải nói việc phải làm');
  // Số vẫn còn (rơi xuống ảnh chụp cũ) — nên `stale` là kênh DUY NHẤT nói rằng mấy con
  // số đang bày ra kia không phải số của bây giờ. Mất cờ này là mất cả cảnh báo.
  assert.equal(b.quota.stale, true);
  assert.equal(b.quota.text, '11%·41%');
});

test('mỗi lý do tụt tầng đều có câu của nó, không rơi vào im lặng', () => {
  for (const reason of ['no-auth', 'login-expired', 'token-expired', 'http', 'timeout', 'network']) {
    const b = badgeOf(healthy({ degraded: reason }), NOW);
    assert.ok(b.quota.note, `${reason} phải nói được một câu`);
    assert.notEqual(b.quota.note, reason, `${reason} không được lọt ra màn hình ở dạng khoá`);
  }
});

test('đăng nhập hết hạn: câu nhắc đưa đúng lệnh đăng nhập lại, không đổ cho quyền Keychain', () => {
  const b = badgeOf(healthy({ degraded: 'login-expired', stale: true }), NOW);
  assert.match(b.quota.note, /claude auth login/);
  assert.doesNotMatch(b.quota.note, /quyền|denied/);
});

test('lý do lạ vẫn ra được một câu, không lọt khoá thô ra màn hình', () => {
  const b = badgeOf(healthy({ degraded: 'chua-tung-gap' }), NOW);
  assert.ok(b.quota.note);
  assert.doesNotMatch(b.quota.note, /chua-tung-gap/);
});

test('không đọc được gì: dấu gạch, không phải "0%·0%"', () => {
  const b = badgeOf({ quota: { ok: false, degraded: 'no-auth' }, stats: {} }, NOW);
  assert.equal(b.quota.text, '—');
  assert.equal(b.quota.tone, 'mute');
  assert.equal(b.quota.stale, true);
  assert.ok(b.quota.note);
});

test('không có hạn mức nào trong trạng thái: vẫn trả huy hiệu, không ném', () => {
  const b = badgeOf({}, NOW);
  assert.equal(b.ok, true);
  assert.equal(b.quota.text, '—');
  assert.equal(b.quota.stale, true, 'không biết gì thì phải coi là số cũ, không phải số tươi');
  assert.deepEqual(b.work, { awake: 0, hot: 0, waiting: 0, waitingList: [] });
});

/**
 * Trường `rest` — thang ngồi-lâu đi RA icon. Ba cửa phải đóng đúng:
 * không sổ / trò chơi tắt → null (bản Swift cũ đọc badge mới cũng chỉ thấy thiếu một
 * trường), đang giữa một động tác nghỉ → bậc null (icon không được giục người vừa nghe
 * lời nó), còn lại → bậc do restStageOf quyết, đúng một nguồn.
 */
test('rest: không sổ hay trò chơi tắt thì null, không bịa số', () => {
  assert.equal(badgeOf(healthy(), NOW).rest, null, 'không truyền sổ thì không có phần nghỉ');
  assert.equal(badgeOf(healthy(), NOW, { on: false, satMin: 200 }).rest, null, 'tắt trò chơi là tắt cả icon');
});

test('rest: bậc theo số phút ngồi, và đang nghỉ dở thì icon phải im', () => {
  const at = (satMin, doing = null) => badgeOf(healthy(), NOW, { on: true, satMin, doing }).rest;
  const hush = REST_STAGE_MIN.dip - 1; // ngay dưới mốc đầu
  const sat = REST_STAGE_MIN.spent + 5; // qua trọn một chu kỳ, chưa tới hai
  assert.deepEqual(at(hush), { satMin: hush, stage: null }, 'dưới mốc đầu là im lặng');
  assert.deepEqual(at(sat), { satMin: sat, stage: 'spent' });
  assert.equal(at(sat, { kind: 'move', id: 'walk', ms: 6e4, leftMs: 3e4 }).stage, null, 'vừa bấm đi bộ mà icon vẫn đỏ là huy hiệu cãi cú bấm');
});

/**
 * Trường `alert` — huy hiệu đã CHỐT HÌNH cho icon (dot/bang/flood), sinh sau `rest` một
 * ngày (9/8). Bậc do MỘT MÌNH thang ngồi-lâu quyết; chỉ động tác NGHỈ mới bịt được lời
 * nhắc, đúng một luật `doing` dùng chung với trường `rest` ngay trên.
 */
test('alert: chưa tới mốc ngồi-lâu nào thì không bật đèn', () => {
  const hush = REST_STAGE_MIN.dip - 1;
  assert.equal(badgeOf(healthy(), NOW, { on: true, satMin: 3, doing: null }).alert, null);
  assert.equal(badgeOf(healthy(), NOW, { on: true, satMin: hush, doing: null }).alert, null);
});

test('alert: bậc do một mình thang ngồi-lâu quyết', () => {
  const mk = (satMin) => badgeOf(healthy(), NOW, { on: true, satMin, doing: null }).alert;
  assert.equal(mk(REST_STAGE_MIN.dip + 1).level, 'dot');
  assert.equal(mk(REST_STAGE_MIN.spent + 5).level, 'bang');
  assert.equal(mk(REST_STAGE_MIN.over + 20).level, 'flood', 'over vẫn là mức mạnh nhất');
});

test('alert: tooltip là đúng một câu ngồi-lâu', () => {
  const spent = REST_STAGE_MIN.spent + 5;
  const say = badgeOf(healthy(), NOW, { on: true, satMin: spent, doing: null }).alert.say;
  assert.match(say, new RegExp(`${spent} phút`), 'câu ngồi-lâu là thứ đã bật đèn, phải có');
  assert.doesNotMatch(say, /\n/, 'không còn tin kèm nào');
});

test('lang: app Dev Tools hỏi ?lang=en thì tooltip ra tiếng Anh, mặc định vẫn tiếng Việt', () => {
  const spent = REST_STAGE_MIN.spent + 5;
  const pet = { on: true, satMin: spent, doing: null };
  const vi = badgeOf(healthy(), NOW, pet).alert.say;
  const en = badgeOf(healthy(), NOW, pet, 'en').alert.say;
  assert.notEqual(en, vi, 'hai ngôn ngữ phải ra hai câu khác nhau');
  assert.doesNotMatch(en, /phút/);
  assert.equal(badgeOf(healthy(), NOW, pet, 'xx').alert.say, vi, 'mã lạ thì về tiếng Việt');
  const note = badgeOf(healthy({ degraded: 'token-expired', stale: true }), NOW, null, 'en').quota.note;
  assert.match(note, /Claude Code/);
});

test('alert: chỉ động tác nghỉ mới bịt lời nhắc, và hai trường hỏi doing cùng một luật', () => {
  const spent = REST_STAGE_MIN.spent + 5;
  const walk = { kind: 'move', id: 'walk', ms: 6e4, leftMs: 3e4 };
  const b = (doing) => badgeOf(healthy(), NOW, { on: true, satMin: spent, doing });
  assert.equal(b(null).alert.level, 'bang');
  assert.equal(b(walk).alert, null, 'vừa bấm đi bộ mà icon vẫn giục là huy hiệu cãi lại cú bấm');
  // Hai trường cạnh nhau phải hỏi `doing` bằng CÙNG một luật. Ca hỏng đã có thật: `rest`
  // nói "đã ngồi quá một chu kỳ" trong lúc `alert` im re, cùng một payload.
  assert.equal(b(null).rest.stage, 'spent', 'trường rest phải nói y hệt trường alert');
  assert.equal(b(walk).rest.stage, null);
  assert.equal(badgeOf(healthy(), NOW, { on: false, satMin: 300 }).alert, null, 'tắt trò chơi là tắt cả icon');
});

/* ── Công tắc trò chơi: `/api/badge` là đường đã rò ───────────────────────────
   Mấy bài trên canh `src/badge.js`, còn khối này canh `server.js`, và nó ở đây vì đường rò
   là chính `/api/badge` — cửa duy nhất mà thanh menu đi qua. Ca hỏng đã đo được: cổng
   `on === false` chỉ đặt ở nhịp nền `petTick`, nên trò chơi đã tắt mà lượt hỏi của huy hiệu
   vẫn cộng tiền, vẫn quan sát nghỉ và vẫn ghi đĩa — đúng 30 giây một lần, suốt ngày, vì app
   Swift hỏi đúng nhịp ấy. Cái công tắc khi ấy chỉ tắt được phần nhìn thấy.

   Nên cổng chuyển vào `withPet`, chỗ MỌI đường vào sổ đều đi qua, và bài test phải chạy
   thật thân hàm đó chứ không so chuỗi: so chuỗi thì dời cổng đi một dòng vẫn xanh.

   Không import `server.js` — nạp file đó là mở cổng và hẹn giờ thật. Cắt thân `withPet` rồi
   dựng lại bằng `new Function` với đúng những cửa nó gọi, cùng cách `test/serverloop.test.js`
   làm với `petTick`. Chạm vào một tên ngoài danh sách ấy là ReferenceError, và đó cũng là
   một phép kiểm. */

const SERVER_SRC = fs.readFileSync(
  path.join(path.dirname(fileURLToPath(import.meta.url)), '..', 'server.js'),
  'utf8',
);

/** Mọi tên `withPet` gọi ra ngoài thân nó. Thêm một cửa mới thì bài test này phải biết. */
const PET_DOORS = [
  'getState',
  'todayLocal',
  'readLedger',
  'emptyLedger',
  'accrue',
  'idleOf',
  'resolveBreak',
  'awayOf',
  'observeRest',
  'writeLedger',
  'petView',
];

/** Thân hàm `withPet` cắt từ mã nguồn, dựng lại thành một hàm gọi được. */
function loadWithPet(doors) {
  const from = SERVER_SRC.indexOf('async function withPet(');
  assert.ok(from > 0, 'không thấy `async function withPet(` — bài test này đã lạc khỏi mã');
  const to = SERVER_SRC.indexOf('\n}\n', from) + 2;
  assert.ok(to > from, 'không thấy chỗ đóng của `withPet`');
  const make = new Function(...PET_DOORS, `${SERVER_SRC.slice(from, to)}\nreturn withPet;`);
  return make(...PET_DOORS.map((k) => doors[k]));
}

/** Cửa giả kèm bộ đếm. `ledger` là sổ mà `readLedger` trả về. */
function petDoors(ledger) {
  const calls = { accrue: 0, observe: 0, write: 0 };
  const doors = {
    getState: async () => ({ usage: { ok: true, series: [{ day: '2026-09-10', usd: 1 }] } }),
    todayLocal: () => '2026-09-10',
    readLedger: async () => ledger,
    emptyLedger: (_series, today) => ({ on: true, credited: today }),
    accrue: (l) => (calls.accrue++, { ...l, coins: 9 }),
    idleOf: () => 0,
    resolveBreak: (l) => l,
    awayOf: () => 0,
    observeRest: (l) => (calls.observe++, l),
    writeLedger: async () => {
      calls.write++;
    },
    petView: (l) => ({ on: l.on !== false, coins: l.coins ?? 0 }),
  };
  return { calls, run: (action) => loadWithPet(doors)(action) };
}

test('công tắc tắt: lượt CHỈ ĐỌC không cộng tiền, không quan sát nghỉ, không ghi đĩa', async () => {
  const off = petDoors({ on: false, coins: 3 });
  const { view } = await off.run(null);
  assert.equal(off.calls.accrue, 0, 'trò chơi tắt mà vẫn cộng tiền thì công tắc chỉ tắt phần nhìn thấy');
  assert.equal(off.calls.observe, 0, 'tắt rồi thì mốc nghỉ không phải việc của lượt này');
  assert.equal(off.calls.write, 0, 'ghi đĩa 30 giây một lần cho một trò chơi đã tắt');
  assert.equal(view.on, false, 'vẫn phải trả về bản xem được, chỉ là không đụng gì vào sổ');
});

test('công tắc tắt: lượt NGƯỜI DÙNG BẤM vẫn chạy đủ, vì cú bấm bật lại đi qua đây', async () => {
  const off = petDoors({ on: false, coins: 3 });
  const { view } = await off.run((l) => ({ ledger: { ...l, on: true }, error: null }));
  assert.equal(off.calls.accrue, 1, 'bật lại phải cộng bù phần đã bỏ, không thì ví đứng yên');
  assert.equal(off.calls.write, 1, 'sổ đổi mà không ghi thì cú bấm mất luôn khi khởi động lại');
  assert.equal(view.on, true);
});

test('trò chơi bật: cổng không đụng vào gì, lượt chỉ đọc vẫn cộng tiền và vẫn quan sát nghỉ', async () => {
  const on = petDoors({ on: true, coins: 3 });
  await on.run(null);
  assert.equal(on.calls.accrue, 1, 'cộng tiền chạy ở mọi lượt kể cả lượt chỉ đọc — luật cũ, không được đổi');
  assert.equal(on.calls.observe, 1, 'mốc nghỉ quan sát theo lượt quét, không theo cú bấm');
});

test('chưa có sổ (lần chạy đầu) không phải là đã tắt — vẫn dựng và vẫn ghi', async () => {
  const first = petDoors(null);
  await first.run(null);
  assert.equal(first.calls.accrue, 1, '`ledger?.on` trên sổ null phải là undefined, đừng bắt nhầm thành tắt');
  assert.equal(first.calls.write, 1, 'sổ mới mà không ghi thì lần mở sau lại dựng lại từ đầu');
});

test('quota.week: khung 7 ngày cho đầu trang AI của Dev Tools', () => {
  const calm = badgeOf(healthy(), NOW);
  assert.deepEqual(calm.quota.week, { used: 41, exhaustInMs: null, known: false, elapsed: 0.57, projected: null });

  const hot = badgeOf(healthy({
    sevenDay: { used: 90, resetsAt: NOW + 86400_000, windowMs: 604800_000, elapsedFrac: 0.8, expired: false,
      forecast: { known: true, willExhaust: true, exhaustInMs: 7200_000, projected: 131 } },
  }), NOW);
  assert.deepEqual(hot.quota.week, { used: 90, exhaustInMs: 7200_000, known: true, elapsed: 0.8, projected: 131 });

  // Khung đã qua mốc reset hay không đọc được: không gửi số không có thật.
  assert.equal(badgeOf(healthy({ sevenDay: { used: 41, expired: true } }), NOW).quota.week, null);
  assert.equal(badgeOf({ quota: { ok: false } }, NOW).quota.week, null);
});

test('work.waiting: đếm phiên đang thức đã xong lượt, chờ người (không tính phiên ngủ hay đang chạy)', () => {
  const b = badgeOf({
    projects: [{ name: 'Kho', sessions: [{ id: 'a', title: 'Sửa lỗi', ccdId: 'local_a', status: 'idle', host: 'claude-desktop' }, { id: 'b', status: 'busy' }, { id: 'c', status: 'idle', sleeping: true }] }],
    unassignedSessions: [{ id: 'd', short: 'd1', status: 'idle', host: 'openmausbot' }],
  }, NOW);
  assert.equal(b.work.waiting, 2);
  assert.deepEqual(b.work.waitingList, [
    { id: 'a', title: 'Sửa lỗi', project: 'Kho', ccdId: 'local_a', host: 'claude-desktop' },
    { id: 'd', title: 'd1', project: null, ccdId: null, host: 'openmausbot' },
  ]);
});

test('Ô Buddy: nét mặt và câu theo hạn mức tuần', async () => {
  const { budMood, budLine } = await import('../public/lib/devtools-view.js');
  const w = (projected, extra = {}) => ({ used: 48, resetsAt: Date.now() + 4 * 864e5, forecast: { known: true, projected, exhaustInMs: null, leftMs: 4 * 864e5 }, ...extra });
  assert.equal(budMood(w(60)), 'happy');
  assert.equal(budMood(w(100)), 'curious');
  assert.equal(budMood({ ...w(150), forecast: { known: true, projected: 150, exhaustInMs: 2 * 864e5, leftMs: 4 * 864e5 } }), 'worried');
  assert.equal(budMood({ used: 3, forecast: { known: false, reason: 'early' } }), 'sleepy');
  assert.equal(budLine(null).tone, 'mute');
  assert.equal(budLine({ ...w(150), forecast: { known: true, projected: 150, exhaustInMs: 2 * 864e5, leftMs: 4 * 864e5 } }).tone, 'warn');
});
