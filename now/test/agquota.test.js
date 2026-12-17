import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import { loopbackPage, parseAgQuota } from '../src/collect/agquota.js';

/**
 * Hạn mức Antigravity.
 *
 * Test này tồn tại vì một lý do rất cụ thể: **đã có một bản dựng sai đúng bằng phần bù**.
 * `~/.gemini/antigravity/scratch/quota_server.py` đếm step chia cho một hằng số tự đặt,
 * in ra 70,5% và gọi là "đã dùng" — trong khi 71% là phần CÒN LẠI và số đã dùng thật là
 * 29,1%. Sai kiểu đó không có triệu chứng nào: con số nằm trong khoảng hợp lý, thanh đo
 * vẽ ra bình thường, và nó khớp với cái người dùng thấy trong app.
 *
 * Nên phép khẳng định quan trọng nhất dưới đây không phải "parse chạy được", mà là
 * **`remainingFraction: 0.715054` phải ra `used ≈ 28,5`**, không phải 71,5.
 *
 * Dữ liệu là phản hồi THẬT, chép nguyên từ một lượt gọi ngày 2026-07-27.
 */

const BODY = {
  response: {
    groups: [
      {
        displayName: 'Gemini Models',
        description: 'Models within this group: Gemini Flash, Gemini Pro',
        buckets: [
          {
            bucketId: 'gemini-weekly',
            displayName: 'Weekly Limit',
            description: 'You have used some of your weekly limit, it will fully refresh in 2 days, 7 hours.',
            window: 'weekly',
            remainingFraction: 0.715054,
            resetTime: '2026-07-29T01:04:42Z',
          },
          {
            bucketId: 'gemini-5h',
            displayName: 'Five Hour Limit',
            description: 'You have used some of your 5-hour limit, it will fully refresh in 3 hours, 25 minutes.',
            window: '5h',
            remainingFraction: 0.3937706,
            resetTime: '2026-07-26T21:17:46Z',
          },
        ],
      },
      {
        displayName: 'Claude and GPT models',
        description: 'Models within this group: Claude Opus, Claude Sonnet, GPT-OSS',
        buckets: [
          {
            bucketId: '3p-weekly',
            displayName: 'Weekly Limit',
            description: 'You have used some of your weekly limit, it will fully refresh in 5 days.',
            window: 'weekly',
            remainingFraction: 0.46214172,
            resetTime: '2026-07-31T17:53:18Z',
          },
          // Không có `description`: server bỏ trường đó khi hồ còn nguyên. Đây chính là ca
          // mà một phép đọc thiếu phòng thủ sẽ ném.
          {
            bucketId: '3p-5h',
            displayName: 'Five Hour Limit',
            window: '5h',
            remainingFraction: 1,
            resetTime: '2026-07-26T22:51:52Z',
          },
        ],
      },
    ],
    description: 'Within each group, models share a weekly limit and a 5-hour limit.',
  },
};

const AT = Date.parse('2026-07-26T17:50:00Z');
const NOW = AT;

test('remainingFraction đổi thành ĐÃ TIÊU, không phải còn lại', () => {
  const q = parseAgQuota(BODY, AT, NOW);
  assert.equal(q.ok, true);

  const [gemini, third] = q.groups;
  const gWeekly = gemini.buckets.find((b) => b.key === 'gemini-weekly');

  // 0.715054 còn lại = 28,49% đã tiêu. Đây là phép khẳng định mà cả file này tồn tại vì nó.
  assert.ok(Math.abs(gWeekly.used - 28.4946) < 0.001, `đã tiêu ra ${gWeekly.used}, phải là ~28,5`);
  assert.ok(Math.abs(gWeekly.remaining - 71.5054) < 0.001);
  assert.equal(Math.round(gWeekly.used + gWeekly.remaining), 100);

  // Hồ còn nguyên: 0% đã tiêu, KHÔNG phải 100%.
  const untouched = third.buckets.find((b) => b.key === '3p-5h');
  assert.equal(untouched.used, 0);
  assert.equal(untouched.remaining, 100);
  assert.equal(untouched.say, null, 'thiếu description phải ra null chứ không phải chuỗi "undefined"');
});

test('hai hồ giữ nguyên là hai, không gộp', () => {
  const q = parseAgQuota(BODY, AT, NOW);
  assert.equal(q.groups.length, 2);
  assert.deepEqual(
    q.groups.map((g) => g.key),
    ['gemini', '3p'],
    'khoá nhóm phải lấy từ bucketId, không lấy từ displayName tiếng Anh',
  );
  assert.equal(q.groups[0].models, 'Gemini Flash, Gemini Pro', 'phần dẫn "Models within this group:" phải bị cắt');
  // Hai hồ lệch nhau rất xa là chuyện bình thường — chính nó là lý do không được cộng.
  assert.equal(q.groups[1].buckets.find((b) => b.key === '3p-5h').used, 0);
  assert.ok(q.groups[0].buckets.find((b) => b.key === 'gemini-5h').used > 60);
});

test('mốc reset và độ dài cửa sổ quy về số dùng được', () => {
  const q = parseAgQuota(BODY, AT, NOW);
  const g5h = q.groups[0].buckets.find((b) => b.key === 'gemini-5h');

  assert.equal(g5h.resetsAt, Date.parse('2026-07-26T21:17:46Z'));
  assert.equal(g5h.windowMs, 5 * 60 * 60 * 1000);
  assert.equal(g5h.expired, false);
  // Còn 3h27 trên cửa sổ 5 giờ → đã trôi khoảng 31%.
  assert.ok(g5h.elapsedFrac > 0.3 && g5h.elapsedFrac < 0.33, `elapsedFrac = ${g5h.elapsedFrac}`);

  const gWeekly = q.groups[0].buckets.find((b) => b.key === 'gemini-weekly');
  assert.equal(gWeekly.windowMs, 7 * 24 * 60 * 60 * 1000);
});

test('mốc reset đã qua thì gắn cờ expired', () => {
  const later = Date.parse('2026-07-26T22:00:00Z');
  const q = parseAgQuota(BODY, AT, later);
  const g5h = q.groups[0].buckets.find((b) => b.key === 'gemini-5h');
  assert.equal(g5h.expired, true);
  assert.equal(g5h.forecast.known, false, 'cửa sổ đã lăn thì không còn gì để dự báo');
});

test('phản hồi hỏng không ném, chỉ nói lý do', () => {
  assert.deepEqual(parseAgQuota(null, AT, NOW), { ok: false, reason: 'broken' });
  assert.deepEqual(parseAgQuota('nope', AT, NOW), { ok: false, reason: 'broken' });
  assert.deepEqual(parseAgQuota({ response: {} }, AT, NOW), { ok: false, reason: 'empty' });
  // Nhóm có mà bucket rỗng cũng là rỗng — không phải một nhóm trống trên màn hình.
  assert.deepEqual(
    parseAgQuota({ response: { groups: [{ displayName: 'X', buckets: [] }] } }, AT, NOW),
    { ok: false, reason: 'empty' },
  );
});

test('bucket thiếu remainingFraction bị bỏ, phần còn lại vẫn hiện', () => {
  const q = parseAgQuota(
    {
      response: {
        groups: [
          {
            displayName: 'Gemini Models',
            buckets: [
              { bucketId: 'gemini-weekly', window: 'weekly', remainingFraction: 0.5, resetTime: '2026-07-29T01:04:42Z' },
              { bucketId: 'gemini-5h', window: '5h' },
            ],
          },
        ],
      },
    },
    AT,
    NOW,
  );
  assert.equal(q.ok, true);
  assert.equal(q.groups[0].buckets.length, 1, 'bucket không có số phải biến mất, không hiện thành 0%');
  assert.equal(q.groups[0].buckets[0].used, 50);
});

test('buckets phẳng không gói nhóm vẫn đọc được', () => {
  const q = parseAgQuota(
    { response: { buckets: [{ bucketId: 'gemini-5h', window: '5h', remainingFraction: 0.25 }] } },
    AT,
    NOW,
  );
  assert.equal(q.ok, true);
  assert.equal(q.groups.length, 1);
  assert.equal(q.groups[0].buckets[0].used, 75);
});

test('ảnh chụp cũ bị gắn cờ stale', () => {
  const fresh = parseAgQuota(BODY, NOW - 60_000, NOW);
  assert.equal(fresh.stale, false);
  const old = parseAgQuota(BODY, NOW - 30 * 60_000, NOW);
  assert.equal(old.stale, true);
  assert.equal(old.ageMs, 30 * 60_000);
});

test('serverPid: bỏ qua tiến trình lịch `multicall`, lấy server --standalone (Antigravity 2.39)', async () => {
  const { serverPid } = await import('../src/collect/agquota.js');
  const LS = '/Applications/Antigravity.app/Contents/Resources/bin/language_server';
  const procs = {
    args: new Map([
      [25926, `${LS} multicall schedule 0 9 * * 1 agentapi new-conversation …`],
      [25927, `${LS} multicall schedule 0 8 * * * agentapi new-conversation …`],
      [42544, `${LS} --standalone --override_ide_name antigravity --https_server_port 0`],
    ]),
  };
  assert.equal(serverPid(procs), 42544);
  // Chỉ còn tiến trình lịch: coi như app đang đóng, không dò nhầm vào nó.
  assert.equal(serverPid({ args: new Map([[25926, `${LS} multicall schedule 0 9 * * 1 agentapi x`]]) }), null);
  // Bản cũ không có `--standalone`: vẫn nhận server thường.
  assert.equal(serverPid({ args: new Map([[7, `${LS} --api_server_url https://x`]]) }), 7);
});

test('hubOf: đọc tờ khai daemon đúng PID, bỏ tờ khai cũ và tờ hỏng', async () => {
  const { hubOf } = await import('../src/collect/agquota.js');
  const fs = await import('node:fs/promises');
  const os = await import('node:os');
  const path = await import('node:path');
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'aghub-'));
  await fs.writeFile(path.join(dir, 'hub_1.json'), JSON.stringify({ pid: 11, httpPort: 1, csrfToken: 'old' }));
  await fs.writeFile(path.join(dir, 'hub_2.json'), '{ hỏng');
  await fs.writeFile(path.join(dir, 'hub_3.json'), JSON.stringify({ pid: 42, httpPort: 54967, csrfToken: 'tok' }));
  await fs.writeFile(path.join(dir, 'other.json'), JSON.stringify({ pid: 42, httpPort: 9, csrfToken: 'x' }));
  assert.deepEqual(await hubOf(42, dir), { pid: 42, port: 54967, token: 'tok' });
  assert.equal(await hubOf(99, dir), null);
  assert.equal(await hubOf(42, path.join(dir, 'missing')), null);
  await fs.rm(dir, { recursive: true });
});

/**
 * Antigravity (đo trên 2.32.2) để `csrfToken` rỗng khi request mang `Sec-Fetch-Mode: cors`,
 * mà `fetch` của Node luôn gắn header đó. Server giả dưới đây làm y như vậy, nên đổi `loopbackPage`
 * về `fetch` là test này đỏ, đúng như cái trang đã ra `no-port` từ 11/11/2026.
 */
test('trang loopback đọc được token mà server giấu khỏi request kiểu trình duyệt', async () => {
  const server = http.createServer((req, res) => {
    const token = req.headers['sec-fetch-mode'] === 'cors' ? '' : 'tok-123';
    res.end(`<script>window.__APP_CONFIG__ = {"csrfToken":"${token}"};</script>`);
  });
  await new Promise((ok) => server.listen(0, '127.0.0.1', ok));
  try {
    const html = await loopbackPage(server.address().port);
    assert.match(html, /"csrfToken":"tok-123"/);
  } finally {
    server.close();
  }
});

test('cổng không đáp 2xx thì trang là null', async () => {
  const server = http.createServer((req, res) => {
    res.statusCode = 400;
    res.end('no');
  });
  await new Promise((ok) => server.listen(0, '127.0.0.1', ok));
  try {
    assert.equal(await loopbackPage(server.address().port), null);
  } finally {
    server.close();
  }
});

test('pickAgEmail: chỉ nhận chuỗi giống email, thiếu thì null', async () => {
  const { pickAgEmail } = await import('../src/collect/agquota.js');
  assert.equal(pickAgEmail({ userStatus: { email: 'a@b.co' } }), 'a@b.co');
  assert.equal(pickAgEmail({ userStatus: { email: '' } }), null);
  assert.equal(pickAgEmail({}), null);
});

test('agStoredEmail: email đăng nhập gần nhất trong app_storage.json, hỏng/thiếu thì null', async () => {
  const { agStoredEmail } = await import('../src/collect/agquota.js');
  const fs = await import('node:fs/promises');
  const os = await import('node:os');
  const path = await import('node:path');
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'agstore-'));
  const f = path.join(dir, 'app_storage.json');
  await fs.writeFile(f, JSON.stringify({ 'agy.onboarding.lastLoginUsername': 'a@b.co' }));
  assert.equal(await agStoredEmail(f), 'a@b.co');
  await fs.writeFile(f, '{ hỏng');
  assert.equal(await agStoredEmail(f), null);
  assert.equal(await agStoredEmail(path.join(dir, 'missing.json')), null);
  await fs.rm(dir, { recursive: true });
});
