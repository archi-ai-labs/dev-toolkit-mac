import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

/**
 * Hai nhịp nền phải nằm rời nhau — canh bằng cách ĐỌC mã nguồn, không import.
 *
 * `server.js` mở cổng và hẹn giờ ngay lúc nạp, nên import nó trong test là dựng một
 * server thật rồi phải đi dọn. Thứ cần canh ở đây lại là hình dạng của mã chứ không phải
 * hành vi lúc chạy, nên đọc file là đủ và rẻ hơn nhiều.
 *
 * Vì sao đáng canh: `B18` (giãn nhịp quét lúc vắng người xem) nằm chờ đúng vì hai việc
 * này từng đi chung một `setInterval`. Gộp lại lần nữa thì mốc nghỉ giãn theo nhịp quét,
 * và nó hỏng đúng ở ca "làm ba tiếng không mở tab nào" — ca duy nhất mốc nghỉ tồn tại để
 * phục vụ. Đó là một lỗi không có triệu chứng nào trên màn hình: mọi thứ vẫn chạy, chỉ có
 * thanh tập trung là lặng lẽ ngừng biết mình đã nghỉ.
 */

const SRC = fs.readFileSync(
  path.join(path.dirname(fileURLToPath(import.meta.url)), '..', 'server.js'),
  'utf8',
);

/** Cả khối máy móc của nhịp quét: từ lúc khai báo hàm tới lượt gọi khởi động nó. */
function scanRegion() {
  const from = SRC.indexOf('function scheduleScan()');
  const to = SRC.indexOf('\nscheduleScan();');
  assert.ok(from > 0, 'không thấy `function scheduleScan()` — test này đã lạc khỏi mã');
  assert.ok(to > from, 'không thấy lượt gọi khởi động `scheduleScan()`');
  return SRC.slice(from, to);
}

test('nhịp quét không đụng gì tới lớp trò chơi', () => {
  const region = scanRegion();
  assert.ok(!region.includes('withPet'), 'mốc nghỉ lọt vào nhịp quét — đúng cái `B18` vừa gỡ ra');
  assert.ok(!region.includes('petLock'), 'hàng đợi sổ pet lọt vào nhịp quét');
});

test('mốc nghỉ có hẹn giờ riêng, chu kỳ cố định', () => {
  const after = SRC.slice(SRC.indexOf('\nscheduleScan();'));
  assert.ok(after.includes('petTick'), 'mốc nghỉ phải nằm NGOÀI nhịp quét');
  assert.ok(/setInterval\([\s\S]{0,200}?petTick[\s\S]{0,200}?\}, PET_MS\)/.test(after), 'mốc nghỉ phải chạy theo PET_MS');
  assert.match(SRC, /const PET_MS = 30_000;/, 'mốc nghỉ giữ 30 giây — không giãn theo số tab');
});

test('nhịp quét đọc số tab ở MỖI lượt, nên phải là setTimeout tự hẹn lại', () => {
  const region = scanRegion();
  assert.ok(region.includes('setTimeout'), 'setInterval không đổi được chu kỳ giữa chừng');
  assert.ok(region.includes('scheduleScan()'), 'thiếu lượt tự hẹn lại thì nhịp nền chạy đúng một lần');
  assert.ok(region.includes('clients.size'), 'chu kỳ phải đọc số client SSE, không phải một hằng số');
});

test('một lượt quét ném lỗi không được giết cả nhịp nền', () => {
  // Cái hẹn kế tiếp nằm SAU chỗ có thể ném. Bản `setInterval` cũ không cần bắt lỗi vì
  // lượt sau vẫn tới; bản tự-hẹn-lại thì một lỗi lọt ra là im lặng dừng hẳn.
  const region = scanRegion();
  assert.ok(/catch\s*\(/.test(region), 'thiếu try/catch — một lượt hỏng là tắt nhịp nền vĩnh viễn');
});

test('lúc vắng người xem thì nhịp thưa hơn, và cả hai số đều nói ra được', () => {
  const m = SRC.match(/const SCAN_MS = \{ watched: ([\d_]+), idle: ([\d_]+) \};/);
  assert.ok(m, 'không đọc được SCAN_MS');
  const watched = Number(m[1].replace(/_/g, ''));
  const idle = Number(m[2].replace(/_/g, ''));
  assert.equal(watched, 30_000, 'có người xem thì giữ nhịp 30 giây như cũ');
  assert.equal(idle, 60_000, 'không ai xem thì 1 phút');
  assert.ok(idle > watched, 'giãn nhịp mà lại dày hơn thì cả mục này vô nghĩa');
});

/* ── Một lượt nền của lớp trò chơi ────────────────────────────────────────────
   Mấy bài trên so chuỗi, và chuỗi thì không bắt được lỗi đắt nhất của nhịp này: `petTick`
   gọi ĐÚNG những cửa nào. Bản trước đi `getState` nên mỗi 30 giây ép một `buildState`
   325–1614 ms, mà `npm test` vẫn xanh y hệt.

   Nên ở đây cắt lấy thân hàm rồi CHẠY THẬT nó với ba cửa giả, đếm số lượt gọi. Vẫn không
   import `server.js` (nạp file đó là mở cổng và hẹn giờ thật), nhưng thứ chạy là đúng mã
   đang ship chứ không phải một bản chép lại.

   Hàm chỉ nhận đúng ba tên: `peekState`, `readLedger`, `withPet`. Chạm vào tên thứ tư —
   `getState` chẳng hạn — là ReferenceError, và đó chính là phép kiểm. */

/** Thân hàm `petTick` cắt từ mã nguồn, dựng lại thành một hàm gọi được. */
function loadPetTick({ peekState, readLedger, withPet }) {
  const from = SRC.indexOf('async function petTick()');
  assert.ok(from > 0, 'không thấy `async function petTick()` — test này đã lạc khỏi mã');
  const to = SRC.indexOf('\n}\n', from) + 2;
  assert.ok(to > from, 'không thấy chỗ đóng của `petTick`');
  const make = new Function('peekState', 'readLedger', 'withPet', `${SRC.slice(from, to)}\nreturn petTick;`);
  return make(peekState, readLedger, withPet);
}

/** Ba cửa giả kèm bộ đếm. `cache` là bản trạng thái mà `peekState` sẽ trả. */
function stubs({ cache = { usage: { ok: true, series: [] } }, ledger = { on: true } } = {}) {
  const calls = { peek: [], ledger: 0, pet: [] };
  return {
    calls,
    peekState: (opt) => (calls.peek.push(opt), cache),
    readLedger: async () => (calls.ledger++, ledger),
    withPet: async (action, opt) => (calls.pet.push(opt), { view: {}, error: null }),
  };
}

test('nhịp nền đọc BẢN TRONG TAY, không châm thêm một lượt dựng nào', async () => {
  const st = stubs();
  await loadPetTick(st)();
  assert.equal(st.calls.peek.length, 1, 'phải hỏi đúng một lượt bản cache');
  assert.equal(st.calls.peek[0].refresh, false, 'thiếu `refresh: false` là peekState tự đi dựng nền');
  assert.equal(st.calls.peek[0].watched, false, 'nhịp nền không phải người xem, không được kéo theo lượt hỏi hạn mức');
  assert.equal(st.calls.pet.length, 1);
  assert.ok(st.calls.pet[0]?.snap, 'phải đưa bản cache vào `withPet`, nếu không nó tự đi `getState`');
});

test('chưa dựng lượt nào thì bỏ lượt, không đụng tới sổ', async () => {
  const st = stubs({ cache: null });
  await loadPetTick(st)();
  assert.equal(st.calls.ledger, 0, 'chưa có gì để quan sát mà vẫn đọc sổ là việc thừa');
  assert.equal(st.calls.pet.length, 0);
});

test('trò chơi tắt: không cộng tiền, không quan sát nghỉ, không ghi đĩa', async () => {
  const st = stubs({ ledger: { on: false } });
  await loadPetTick(st)();
  assert.equal(st.calls.pet.length, 0, 'công tắc tắt mà nhịp nền vẫn chạy thì nó chỉ tắt phần nhìn thấy');
});

test('sổ chưa có (lần chạy đầu) vẫn dựng được, đừng nhầm với công tắc tắt', async () => {
  const st = stubs({ ledger: null });
  await loadPetTick(st)();
  assert.equal(st.calls.pet.length, 1, 'chưa có sổ là chưa có sổ, không phải đã tắt trò chơi');
});

test('lượt người dùng bấm vẫn dựng bản mới — chỉ nhịp nền, /api/state và badge đi bằng cache', () => {
  // Bản cache chỉ đi ra qua `peekState`, nên đếm chỗ gọi nó là đếm mọi cửa đọc bản cũ. Badge
  // là cửa mới nhất (22/10): nó hỏi mỗi 30 giây như `petTick` và chỉ được chờ 4 giây, xem
  // `badgeState`. Thêm một cửa nữa ở đây mà là cửa của cú bấm thì cú bấm chốt sổ trên bản cũ.
  assert.match(SRC, /const state = snap \?\? \(await getState\(\{ watched: false \}\)\);/, 'withPet mặc định vẫn phải tự dựng');
  const peeks = SRC.match(/(?<!function )peekState\(\{[^}]*\}\)/g) ?? [];
  assert.deepEqual(peeks, [
    'peekState({ watched: false, badge: true })',
    'peekState({ watched: false, refresh: false })',
    'peekState({ watched: true })',
    'peekState({ watched: true })', // /api/quotas: chỉ đọc, không chốt gì
  ]);
});

/* ── Cửa /api/pet không giữ hàng đợi sổ trong lúc dựng ──────────────────────────
   Hàng đợi `petLock` chỉ bọc phần đọc-sửa-ghi sổ. Ngày 22/10 lượt `GET /api/pet` của popover
   giữ hàng suốt một `buildState`, và `/api/badge` xếp sau nó chờ 27 giây. */

const petHandlerSrc = () => {
  const from = SRC.indexOf('function petHandler(');
  assert.ok(from > 0, 'không thấy `function petHandler(` — test này đã lạc khỏi mã');
  return SRC.slice(from, SRC.indexOf('\n}\n', from));
};

test('`petFresh` dựng bản mới XONG rồi mới vào hàng đợi sổ', async () => {
  const from = SRC.indexOf('const petFresh =');
  assert.ok(from > 0, 'không thấy `const petFresh =`');
  const line = SRC.slice(from, SRC.indexOf('\n', from));
  const log = [];
  const petFresh = new Function('getState', 'petLock', `${line}\nreturn petFresh;`)(
    async (opt) => (log.push(['get', opt]), { built: true }),
    (fn) => (log.push(['lock']), fn()),
  );
  await petFresh(async (snap) => log.push(['run', snap]));
  assert.deepEqual(log, [['get', { watched: false }], ['lock'], ['run', { built: true }]]);
});

test('mọi cửa của /api/pet đi qua `petFresh`, không khoá thẳng', () => {
  const handler = petHandlerSrc();
  assert.ok(!handler.includes('petLock('), 'khoá thẳng là chờ `getState` TRONG hàng, badge phải chờ theo');
  assert.equal((handler.match(/petFresh\(/g) ?? []).length, 2, 'GET và POST');
  const calls = handler.match(/withPet\(/g) ?? [];
  const withSnap = handler.match(/withPet\([^\n]*\{ snap \}\)/g) ?? [];
  assert.equal(withSnap.length, calls.length, 'một lượt `withPet` thiếu `snap` lại tự đi `getState` trong hàng');
});

/* ── Badge không chờ lượt dựng ────────────────────────────────────────────────
   App Swift chỉ chờ `/api/badge` 4 giây rồi vẽ "—". Lượt dựng đo ngày 22/10 là 3,9–17,6 giây,
   nên badge phải trả bản trong tay và để lượt dựng chạy ở nền. Cùng cách cắt thân hàm như
   `petTick` ở trên, với đúng những cửa hàm ấy gọi. */

/** Thân một hàm cắt từ mã nguồn, dựng lại với đúng những tên nó được phép chạm. */
function loadFn(head, names, values) {
  const from = SRC.indexOf(head);
  assert.ok(from > 0, `không thấy \`${head}\` — test này đã lạc khỏi mã`);
  const to = SRC.indexOf('\n}\n', from) + 2;
  const name = head.match(/function (\w+)/)[1];
  return new Function(...names, `${SRC.slice(from, to)}\nreturn ${name};`)(...values);
}

function badgeDoors(cache) {
  const calls = { peek: [], get: [] };
  const fn = loadFn(
    'async function badgeState()',
    ['peekState', 'getState'],
    [(opt) => (calls.peek.push(opt), cache), async (opt) => (calls.get.push(opt), { fresh: true })],
  );
  return { calls, run: fn };
}

test('badge có bản trong tay thì trả ngay, không chờ `getState`', async () => {
  const cache = { generatedAt: 1 };
  const b = badgeDoors(cache);
  assert.equal(await b.run(), cache);
  assert.equal(b.calls.get.length, 0, 'chờ `getState` ở đây là chờ trọn một lượt dựng, quá mốc 4 giây của app');
  assert.deepEqual(b.calls.peek, [{ watched: false, badge: true }], 'thiếu `badge: true` thì lượt dựng nền không hỏi lại hạn mức');
});

test('badge chưa có bản nào (vừa khởi động) thì mới chờ lượt dựng', async () => {
  const b = badgeDoors(null);
  assert.deepEqual(await b.run(), { fresh: true });
  assert.deepEqual(b.calls.get, [{ watched: false, badge: true }]);
});

test('`peekState` đưa `badge` xuống lượt dựng nền', () => {
  const calls = [];
  const peek = loadFn(
    'function peekState(',
    ['cache', 'building', 'cacheFull', 'buildingFull', 'STALE_MS', 'getState', 'broadcast', 'clients'],
    [{ generatedAt: 0 }, null, true, false, 1500, (opt) => (calls.push(opt), Promise.resolve({})), () => {}, { size: 0 }],
  );
  peek({ watched: false, badge: true });
  assert.deepEqual(calls, [{ force: true, watched: false, badge: true }]);
  calls.length = 0;
  peek({ watched: true });
  assert.equal(calls[0].badge, false, 'cửa khác của `peekState` không được tự bật cờ badge');
});
