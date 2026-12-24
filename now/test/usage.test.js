import test from 'node:test';
import assert from 'node:assert/strict';
import {
  parseUsageLine,
  normalizeModel,
  costOf,
  localDay,
  mergeRollup,
  inputSignature,
  PRICES,
  priceOf,
} from '../src/collect/usage.js';

/**
 * Ba chỗ mà sai là dashboard nói dối mà KHÔNG hỏng: khử trùng lặp, quy đổi ngày
 * theo giờ máy, và gộp sổ. Cả ba đều trả về một con số trông hoàn toàn hợp lý.
 */

const LINE = JSON.stringify({
  type: 'assistant',
  requestId: 'req_A',
  uuid: 'uuid_A',
  timestamp: '2026-07-25T14:05:16.561Z',
  cwd: '/Users/x/Projects/demo',
  entrypoint: 'claude-desktop',
  sessionId: 'sess_1',
  isSidechain: false,
  attributionMcpServer: 'Claude Browser',
  message: {
    model: 'claude-opus-5',
    usage: {
      input_tokens: 2,
      output_tokens: 475,
      cache_creation_input_tokens: 24137,
      cache_read_input_tokens: 29940,
      cache_creation: { ephemeral_1h_input_tokens: 24137, ephemeral_5m_input_tokens: 0 },
      speed: 'standard',
    },
  },
});

test('bóc đủ mọi chiều cần thiết từ một dòng assistant', () => {
  const r = parseUsageLine(LINE);
  assert.equal(r.id, 'req_A');
  assert.equal(r.model, 'claude-opus-5');
  assert.equal(r.out, 475);
  assert.equal(r.cr, 29940);
  assert.equal(r.cw1, 24137, 'cache ghi TTL 1 giờ đắt gấp rưỡi mức 5 phút — không được gộp chung');
  assert.equal(r.cw5, 0);
  assert.equal(r.mcp, 'Claude Browser', 'nhãn quy trách nhiệm là thứ không suy ra được từ chỗ nào khác');
});

test('dòng không mang usage bị loại — user, tool result, meta chiếm phần lớn file', () => {
  assert.equal(parseUsageLine('{"type":"user","message":{"content":"chào"}}'), null);
  assert.equal(parseUsageLine(JSON.stringify({ type: 'assistant', message: { model: 'x' } })), null);
  assert.equal(parseUsageLine(''), null);
});

test('dòng cụt (file đang được ghi dở) trả null chứ không ném', () => {
  assert.equal(parseUsageLine(LINE.slice(0, 120)), null);
});

test('thiếu requestId thì lùi về uuid — nếu không là mất hẳn hàng đó', () => {
  const noReq = JSON.parse(LINE);
  delete noReq.requestId;
  assert.equal(parseUsageLine(JSON.stringify(noReq)).id, 'uuid_A');
});

/* ── Ngày địa phương ──────────────────────────────────────────────────────── */

/**
 * Ngày địa phương của một mốc, dựng bằng bảng múi giờ của ICU thông qua `Intl`.
 *
 * Vế mong đợi phải được tính bằng một đường KHÁC với thân hàm đang kiểm. Nếu nó cũng đi
 * qua `getFullYear`/`getMonth`/`getDate` rồi `padStart` y như `localDay` thì hai bên
 * hỏng giống hệt nhau vẫn bằng nhau, và bài test chỉ còn là bản chép lại code.
 * Dùng `formatToParts` chứ không dùng `format`, vì mẫu hiển thị đổi theo locale còn tên
 * từng phần thì không, nhờ vậy máy nào cũng ghép ra đúng dạng YYYY-MM-DD.
 */
const dayByIntl = (iso) => {
  const parts = new Intl.DateTimeFormat('en-US', {
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).formatToParts(new Date(Date.parse(iso)));
  const part = (type) => parts.find((p) => p.type === type).value;
  return `${part('year')}-${part('month')}-${part('day')}`;
};

/**
 * Số phút mà múi giờ đang chạy đi TRƯỚC UTC, tính ngay tại mốc được hỏi.
 *
 * `getTimezoneOffset` trả về số phút phải cộng vào giờ địa phương để ra UTC, nên dấu
 * của nó ngược với cách người ta đọc "UTC+7". Đảo dấu ở đây để phần dưới còn đọc được.
 * Phải hỏi tại đúng mốc chứ không hỏi `new Date()`, vì máy có thể đang trong mùa hè
 * còn mốc thì không, hoặc ngược lại ở nam bán cầu.
 */
const aheadOfUtcMinutes = (iso) => -new Date(Date.parse(iso)).getTimezoneOffset();

test('timestamp UTC được quy về ngày ĐỊA PHƯƠNG, không cắt chuỗi', () => {
  // 2026-07-25T20:30Z ở UTC+7 đã là 26/07 lúc 03:30 sáng. Cắt mười ký tự đầu
  // cho ra 25/07, tức là dồn nhầm cả buổi sáng sang ngày hôm trước.
  const iso = '2026-07-25T20:30:00.000Z';
  assert.equal(localDay(iso), dayByIntl(iso));

  // Cặp assert dưới đây là phần khoá được ở UTC, tức ở cả bốn phiên bản Node của job
  // `test`. Hàm nhận vào một KHOẢNH KHẮC chứ không phải một chuỗi, nên cùng một khoảnh
  // khắc viết theo hai offset phải cho ra cùng một ngày. Bản cắt chuỗi chỉ đọc phần chữ
  // trước chữ T, vì vậy nó lệch đúng một ngày ở mọi múi giờ, kể cả UTC nơi hai mốc Z của
  // nhánh dưới không tài nào lệch được.
  const sameInstant = '2026-07-26T03:30:00+07:00';
  assert.equal(
    localDay(sameInstant),
    localDay(iso),
    'cùng một khoảnh khắc viết theo hai offset phải ra cùng một ngày, vì hàm quy đổi mốc chứ không cắt chuỗi',
  );
  assert.equal(localDay(sameInstant), dayByIntl(iso));

  // Mốc 20:30Z chỉ rơi sang ngày khác khi máy chạy ở offset từ +3:30 trở lên, nên
  // assert thẳng `notEqual` trên nó là ép cả châu Âu lẫn châu Mỹ phải đỏ. Repo đã
  // public, người clone ở múi giờ nào cũng phải chạy được, vì vậy mốc chứng minh
  // được dựng theo offset đang chạy: máy đi trước UTC thì lấy giờ cuối ngày UTC,
  // máy đi sau thì lấy giờ đầu ngày UTC. Ở đúng UTC thì không mốc Z nào lệch được
  // nên nhánh này nghỉ, và phần khoá cho UTC đã nằm ở assert ngay bên trên.
  const lastMinute = '2026-07-25T23:59:00.000Z';
  const firstMinute = '2026-07-25T00:00:00.000Z';
  const probe =
    aheadOfUtcMinutes(lastMinute) > 0 ? lastMinute : aheadOfUtcMinutes(firstMinute) < 0 ? firstMinute : null;

  if (probe) {
    assert.equal(localDay(probe), dayByIntl(probe));
    assert.notEqual(
      localDay(probe),
      probe.slice(0, 10),
      'ngoài UTC thì cắt chuỗi phải cho kết quả khác, vì đó là cả lý do hàm này tồn tại',
    );
  }
});

test('mốc thời gian rác trả null chứ không NaN', () => {
  assert.equal(localDay('không phải ngày'), null);
  assert.equal(localDay(undefined), null);
  // Ngày 32 tháng 7 không tồn tại nên `Date.parse` trả NaN, trong khi mười ký tự đầu
  // vẫn đủ hình dạng một ngày. Ca này khoá rằng cửa vào là phép parse thật chứ không
  // phải phép nhìn mặt chuỗi, vì bản cắt chuỗi sẽ trả ra "2026-07-32" thay cho null.
  assert.equal(localDay('2026-07-32T10:00:00.000Z'), null);
});

/* ── Chữ ký đầu vào (điều kiện dùng lại cache) ────────────────────────────── */

/**
 * Chữ ký này thay cho cái đồng hồ 15 giây cũ, nên nó gánh nguyên trách nhiệm "khi nào
 * thì ĐƯỢC phép trả số cũ". Sai một chiều thì dashboard đứng hình mà vẫn trông như đang
 * sống; sai chiều kia thì cả phép cộng chạy lại mỗi nửa phút cho không.
 */
const SIG = (over = {}) =>
  inputSignature(
    over.entries ?? [
      ['/t/a.jsonl', 100],
      ['/t/b.jsonl', 250],
    ],
    over.today ?? '2026-07-28',
    over.hostCount ?? 3,
    over.winSig ?? '5h:1000:|7d:2000:',
  );

test('cùng đầu vào thì cùng chữ ký, kể cả khi readdir trả ngược thứ tự', () => {
  // `findTranscripts` đi theo thứ tự `readdir`, thứ không hứa hẹn gì giữa hai lượt.
  // Không sắp xếp thì một lượt đảo thứ tự là trượt memo mà chẳng có gì đổi thật.
  assert.equal(
    SIG(),
    SIG({
      entries: [
        ['/t/b.jsonl', 250],
        ['/t/a.jsonl', 100],
      ],
    }),
  );
});

test('file dài thêm một byte là chữ ký phải đổi', () => {
  assert.notEqual(
    SIG(),
    SIG({
      entries: [
        ['/t/a.jsonl', 101],
        ['/t/b.jsonl', 250],
      ],
    }),
  );
});

test('transcript mới xuất hiện hoặc bị dọn đi đều đổi chữ ký', () => {
  const thêm = SIG({
    entries: [
      ['/t/a.jsonl', 100],
      ['/t/b.jsonl', 250],
      ['/t/c.jsonl', 0],
    ],
  });
  const bớt = SIG({ entries: [['/t/a.jsonl', 100]] });
  assert.notEqual(SIG(), thêm);
  assert.notEqual(SIG(), bớt);
  assert.notEqual(thêm, bớt);
});

test('qua nửa đêm là chữ ký đổi dù đĩa đứng yên', () => {
  // Chuỗi ngày của chart cắt theo NGÀY HÔM NAY. Bỏ ngày ra khỏi chữ ký thì lúc 00:00
  // chart treo lại ở hôm qua cho tới khi có ai đó gõ một câu vào Claude.
  assert.notEqual(SIG(), SIG({ today: '2026-07-29' }));
});

test('sổ app chủ lớn lên, hoặc hạn mức vừa reset, cũng đổi chữ ký', () => {
  assert.notEqual(SIG(), SIG({ hostCount: 4 }));
  assert.notEqual(SIG(), SIG({ winSig: '5h:9999:|7d:2000:' }));
});

/* ── Chuẩn hoá model + giá ────────────────────────────────────────────────── */

test('hậu tố ngày và cửa sổ 1M vẫn là cùng một model một giá', () => {
  assert.equal(normalizeModel('claude-haiku-4-5-20251001'), 'claude-haiku-4-5');
  assert.equal(normalizeModel('claude-fable-5[1m]'), 'claude-fable-5');
  assert.equal(normalizeModel('claude-opus-5'), 'claude-opus-5');
});

test('model lạ trả null chứ không phải 0 — 0 trông y hệt "miễn phí"', () => {
  assert.equal(costOf({ model: '<synthetic>', day: '2026-07-25', inTok: 0, out: 0, cw: 0, cw5: 0, cw1: 0, cr: 0 }), null);
  assert.equal(costOf({ model: 'claude-tương-lai-9', day: '2026-07-25', inTok: 10, out: 10, cw: 0, cw5: 0, cw1: 0, cr: 0 }), null);
});

test('hệ số cache đúng: ghi 5 phút ×1,25 · ghi 1 giờ ×2 · đọc ×0,1 giá input', () => {
  const base = { model: 'claude-opus-5', day: '2026-07-25', inTok: 0, out: 0, cw: 0, cw5: 0, cw1: 0, cr: 0 };
  const p = PRICES['claude-opus-5'];
  const at = (over) => costOf({ ...base, ...over }) * 1e6;

  assert.equal(at({ inTok: 1e6 }) / 1e6, p.in);
  assert.equal(at({ out: 1e6 }) / 1e6, p.out);
  assert.equal(at({ cw5: 1e6 }) / 1e6, p.in * 1.25);
  assert.equal(at({ cw1: 1e6 }) / 1e6, p.in * 2);
  assert.equal(at({ cr: 1e6 }) / 1e6, p.in * 0.1);
});

test('bản ghi đời cũ không tách TTL thì dồn về mức 5 phút, không bỏ sót', () => {
  const old = { model: 'claude-opus-5', day: '2026-07-25', inTok: 0, out: 0, cw: 1e6, cw5: 0, cw1: 0, cr: 0 };
  assert.equal(costOf(old) * 1e6, PRICES['claude-opus-5'].in * 1.25 * 1e6);
});

test('giá giới thiệu áp theo NGÀY của lượt gọi, không theo hôm nay', () => {
  // Không model nào đang chạy giá giới thiệu: dựng một model thử, xoá sau khi kiểm.
  PRICES['claude-thử-intro'] = { in: 3, out: 15, intro: { in: 2, out: 10, until: '2026-08-31' } };
  try {
    const row = { model: 'claude-thử-intro', inTok: 1e6, out: 0, cw: 0, cw5: 0, cw1: 0, cr: 0 };
    assert.equal(costOf({ ...row, day: '2026-07-25' }), 2, 'trong hạn → giá giới thiệu');
    assert.equal(costOf({ ...row, day: '2026-09-01' }), 3, 'quá hạn → giá thường');
    assert.equal(costOf({ ...row, day: '2026-08-31' }), 2, 'đúng ngày cuối vẫn còn trong hạn');
  } finally { delete PRICES['claude-thử-intro'] }
});

test('model đời mới có giá, không rơi vào "không tính được"', () => {
  for (const m of ['claude-fable-5-2', 'claude-fable-5-1', 'claude-opus-5-6', 'claude-opus-5-5', 'claude-sonnet-5-6', 'claude-sonnet-5-5', 'claude-haiku-5-5', 'claude-mythos-5-2']) {
    assert.notEqual(costOf({ model: m, day: '2026-12-08', inTok: 1, out: 1, cw: 0, cw5: 0, cw1: 0, cr: 0 }), null, m);
  }
  assert.equal(normalizeModel('claude-opus-5-5[1m]'), 'claude-opus-5-5');
});

test('model chưa có giá thì mượn bản gần nhất cùng hạng', () => {
  const same = (m, as) => assert.equal(priceOf(m), PRICES[as], `${m} → ${as}`);
  same('claude-opus-5-7', 'claude-opus-5-6');
  same('claude-opus-5-10-20270101', 'claude-opus-5-6');
  same('claude-opus-6[1m]', 'claude-opus-5-6');
  same('claude-sonnet-5-3', 'claude-sonnet-5');
  same('claude-sonnet-4-5-20250929', 'claude-sonnet-4-6');
  same('claude-3-5-haiku-20241022', 'claude-haiku-4-5');
  same('claude-haiku-latest', 'claude-haiku-5-5');
  same('claude-opus-5-20260701', 'claude-opus-5');
  for (const m of ['<synthetic>', 'gpt-9', 'claude-thử-9', 'my-opus-5', '', null]) assert.equal(priceOf(m), null, String(m));
});

test('giá cache đọc riêng của đời 5.1 / 5.2 / 5.5 / 5.6 thay cho hệ số 0,1', () => {
  const row = { day: '2026-12-08', inTok: 0, out: 0, cw: 0, cw5: 0, cw1: 0, cr: 1e6 };
  assert.equal(costOf({ ...row, model: 'claude-opus-5-5' }), 0.2);
  assert.equal(costOf({ ...row, model: 'claude-fable-5-2' }), 0.2);
  assert.equal(costOf({ ...row, model: 'claude-sonnet-5-5' }), 0.1);
  assert.equal(costOf({ ...row, model: 'claude-opus-5-6' }), 0.2);
  assert.equal(costOf({ ...row, model: 'claude-sonnet-5-6' }), 0.1);
  assert.equal(costOf({ ...row, model: 'claude-fable-5-1' }), 0.25);
  // fast giữ đúng tỉ lệ của model (0,05 × giá fast), theo trang giá công khai
  assert.equal(costOf({ ...row, model: 'claude-opus-5-6', speed: 'fast' }), 0.4);
});

test('Haiku 5.5: prompt một lượt vượt 100K thì sang bậc giá dài', () => {
  const row = { model: 'claude-haiku-5-5', day: '2026-12-08', out: 0, cw: 0, cw5: 0, cw1: 0, cr: 0 };
  assert.equal(costOf({ ...row, inTok: 100_000 }) * 1e6, 0.1 * 100_000, 'đúng 100K vẫn bậc thường');
  assert.equal(costOf({ ...row, inTok: 200_000 }) * 1e6, 0.5 * 200_000, 'vượt 100K → bậc dài');
  // hàng cộng gộp: 10 lượt × 20K = 200K tổng nhưng mỗi lượt chỉ 20K → bậc thường
  assert.equal(costOf({ ...row, inTok: 200_000, msgs: 10 }) * 1e6, 0.1 * 200_000);
});

test('Sonnet 5: giá $2/$10 là giá thường, kể cả sau 31/8', () => {
  const row = { model: 'claude-sonnet-5', inTok: 1e6, out: 0, cw: 0, cw5: 0, cw1: 0, cr: 0 };
  assert.equal(costOf({ ...row, day: '2026-09-01' }), 2);
});

test('fast mode tính giá riêng, không lẫn với giá thường', () => {
  const row = { model: 'claude-opus-5', day: '2026-07-25', inTok: 0, out: 1e6, cw: 0, cw5: 0, cw1: 0, cr: 0 };
  assert.equal(costOf({ ...row, speed: 'fast' }) * 1e6, PRICES['claude-opus-5'].fast.out * 1e6);
  assert.equal(costOf({ ...row, speed: 'standard' }) * 1e6, PRICES['claude-opus-5'].out * 1e6);
});

/* ── Gộp sổ ───────────────────────────────────────────────────────────────── */

const day = (v) => new Map([['claude-opus-5', { msgs: v, inTok: v, out: v, cw5: v, cw1: v, cr: v }]]);

test('sổ giữ lại ngày mà transcript đã bị Claude Code dọn mất', () => {
  const saved = new Map([['2026-07-01', day(100)]]);
  const live = new Map([['2026-07-25', day(5)]]);
  const m = mergeRollup(saved, live);
  assert.equal(m.get('2026-07-01').get('claude-opus-5').out, 100, 'ngày cũ không còn trên đĩa vẫn phải còn trong sổ');
  assert.equal(m.get('2026-07-25').get('claude-opus-5').out, 5);
});

test('gộp lấy MAX — quét live đếm hụt không được phép xoá con số đã đúng', () => {
  // Đây là ca thật: một transcript của ngày hôm đó bị xoá giữa chừng, nên lượt
  // quét sau chỉ còn thấy một phần. Đè thẳng là tự tay làm hỏng lịch sử.
  const saved = new Map([['2026-07-20', day(1000)]]);
  const live = new Map([['2026-07-20', day(30)]]);
  assert.equal(mergeRollup(saved, live).get('2026-07-20').get('claude-opus-5').out, 1000);
});

test('ngày đang chạy vẫn tăng lên được — max không đóng băng hôm nay', () => {
  const saved = new Map([['2026-07-25', day(10)]]);
  const live = new Map([['2026-07-25', day(42)]]);
  assert.equal(mergeRollup(saved, live).get('2026-07-25').get('claude-opus-5').out, 42);
});

test('gộp không sửa vào sổ cũ đang giữ trong bộ nhớ', () => {
  const saved = new Map([['2026-07-20', day(1000)]]);
  mergeRollup(saved, new Map([['2026-07-20', day(9999)]]));
  assert.equal(saved.get('2026-07-20').get('claude-opus-5').out, 1000);
});

test('model mới xuất hiện trong ngày đã có sẵn thì được thêm, không đè', () => {
  const saved = new Map([['2026-07-20', day(50)]]);
  const live = new Map([['2026-07-20', new Map([['claude-fable-5', { msgs: 1, inTok: 1, out: 7, cw5: 0, cw1: 0, cr: 0 }]])]]);
  const merged = mergeRollup(saved, live).get('2026-07-20');
  assert.equal(merged.get('claude-opus-5').out, 50);
  assert.equal(merged.get('claude-fable-5').out, 7);
});
