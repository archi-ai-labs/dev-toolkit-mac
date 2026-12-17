import crypto from 'node:crypto';
import fs from 'node:fs/promises';
import path from 'node:path';
import {
  CURSOR_ANALYTICS_DAYS,
  CURSOR_API_BASE,
  CURSOR_API_CACHE,
  CURSOR_STALE_MS,
  CURSOR_STATE_DB,
  CURSOR_TTL_MS,
} from '../config.js';
import { run } from '../lib/sh.js';
import { forecastOf } from './quota.js';

/**
 * Hạn mức gói Cursor — bề mặt thứ hai trả tiền theo tháng, và cũng là bề mặt thứ hai
 * mà con số "đã tiêu bao nhiêu" **không nằm trên đĩa**.
 *
 * Cursor cất mọi thứ nó biết về usage ở server, client chỉ hỏi lúc mở tab Dashboard.
 * Không có file cache, không có sổ theo ngày, không có gì để đọc nguội — nên muốn đưa
 * nó lên đây thì bắt buộc phải gọi endpoint, đúng như Claude (xem `collect/quota.js`).
 *
 * Cùng bộ đánh đổi ấy, và ở đây gắt hơn một bậc: đây là **RPC nội bộ của client**, giao
 * thức Connect, không có một dòng tài liệu nào. Anysphere đổi hình dạng là hỏng, không
 * ai báo trước. Nên mọi trường đọc phòng thủ, hỏng thì rơi xuống ảnh chụp cũ, và không
 * đường nào ném lỗi ra ngoài.
 *
 * ## Cái bẫy lớn nhất: `limit` KHÔNG phải trần dùng
 *
 * Phản hồi có `limit: 2000` và `includedSpend: 2000` nằm ngay cạnh `totalSpend: 4883`.
 * Đọc thẳng ra "đã tiêu 4883/2000 = 244%". Nhưng chính phản hồi đó nói `totalPercentUsed:
 * 14.15`. Hai con số cách nhau mười bảy lần.
 *
 * Lý do: **2000 xu là GIÁ GÓI ($20/tháng), không phải trần dùng.** Trần thật lớn hơn
 * nhiều và không có trường nào chứa nó — nó chỉ hiện ra qua phần trăm.
 *
 * Nên module này suy ngược trần ra từ phần trăm: `trần = đã tiêu ÷ phần trăm`. Trên máy
 * này ra $300 cho nhóm model tự chọn, $45 cho nhóm gọi tên, tổng $345 — ba số tròn trịa,
 * khớp tới từng xu, tức là giả định đúng chứ không phải trùng hợp.
 *
 * Nói cách khác: **phần trăm là số gốc, trần là số suy ra.** Bất cứ lúc nào suy không nổi
 * (chưa tiêu gì nên chưa có phần trăm để chia), giao diện vẫn còn phần trăm để hiện — và
 * đó vẫn đúng cái con số Cursor tự hiện trong app của nó.
 *
 * ## Mấy chuỗi `displayMessage` thì bỏ hẳn
 *
 * Phản hồi mang ba câu tiếng Anh dựng sẵn, và chúng **mâu thuẫn nhau**: `displayMessage`
 * nói "You've hit your usage limit" trong khi hai câu kia nói mới dùng 14% và 4%. Chúng
 * là template mà server gửi kèm cho client tự chọn theo ngữ cảnh, không phải kết luận.
 * Chép lên dashboard thì có ngày báo cạn hạn mức giữa lúc còn 86%.
 */

/** Bao lâu thì thôi gọi lại sau một lượt hỏng, theo từng kiểu hỏng. */
const BACKOFF_MS = {
  // Cài một ứng dụng là việc của con người, không phải của một lượt quét 30 giây. Lâu
  // nhất bảng này, nhưng vẫn có hạn: cài Cursor xong không phải khởi động lại dashboard.
  'not-installed': 30 * 60 * 1000,
  'no-auth': 10 * 60 * 1000,
  // Ngắn hơn `no-auth`: người dùng vừa bấm "Always Allow" thì số nên hiện sớm.
  'no-keychain': 2 * 60 * 1000,
  'token-expired': 10 * 60 * 1000,
  http: 5 * 60 * 1000,
  timeout: 60 * 1000,
  network: 60 * 1000,
};

let memo = null; // { at, body, agg } — lượt gọi thành công gần nhất
let blockUntil = 0;
let blockFail = null;
let calls = 0;

/** Số nguyên 64-bit của protobuf sang JSON là CHUỖI, không phải số. */
const n = (v) => {
  const x = Number(v);
  return Number.isFinite(x) ? x : 0;
};

/**
 * Phần trăm nhỏ nhất còn chia được để suy ra trần.
 *
 * Phần trăm về server tính ở độ chính xác đầy đủ (`15.726666666666667`), nên sai số làm
 * tròn không phải mối lo — mối lo duy nhất là chia cho 0 ở đầu chu kỳ, lúc chưa tiêu gì.
 */
const MIN_PCT = 0.05;

/**
 * Trần suy ngược từ phần trăm, làm tròn về đơn vị đô.
 *
 * Hạn mức bán theo đô chẵn, còn phép chia thì nhả ra `30003.1` vì `totalSpend` ở cấp cao
 * nhất là số nguyên xu đã cắt đuôi trong khi phần trăm thì không. Làm tròn về $1 gần nhất
 * trả lại con số người ta thật sự mua; lệch quá 1% thì tức là giả định "phần trăm = đã
 * tiêu ÷ trần" sai ở đâu đó, và lúc đó thà không có số còn hơn có số bịa.
 */
export function ceilingFrom(cents, pct) {
  // `cents <= 0` mà phần trăm dương là hai nguồn đang cãi nhau (bảng model chia nhóm sai),
  // không phải một trần bằng 0. Đo được 11/10: nhóm tự chọn 17,5% trên $0.
  if (!Number.isFinite(cents) || cents <= 0 || !Number.isFinite(pct) || pct < MIN_PCT) return null;
  const raw = (cents / pct) * 100;
  const rounded = Math.round(raw / 100) * 100;
  return Math.abs(raw - rounded) <= raw * 0.01 ? rounded : null;
}

/**
 * Một nhóm hạn mức, mang **đúng hình dạng cửa sổ hạn mức của Claude**.
 *
 * Cố ý trùng khuôn: `lib/quota.js` phía client đã có sẵn cả thanh ba mảng, phép chấm kết
 * cục, và tooltip trải ra chữ — tất cả chỉ đòi `used`/`resetsAt`/`windowMs`/`forecast`.
 * Đây không phải trùng khuôn gượng ép, vì luật nền của hai bên giống nhau tới từng chữ:
 * **hạn mức không cộng dồn**, nên phần chưa dùng tới lúc reset là tiền đã trả rồi bỏ đi,
 * và "còn nhiều" là báo cáo về một khoản lỗ chứ không phải một tin tốt.
 *
 * Khác đúng một chỗ, và nó nằm ở giao diện chứ không ở đây: chạm trần bên Claude là **bị
 * chặn**, còn bên Cursor là **hết phần đã trả** — sau đó tính tiền tiếp hay dừng lại còn
 * tuỳ hạn mức chi tiêu người dùng tự đặt, thứ dashboard không đọc được. Nên chỗ nào Claude
 * nói "ngồi không" thì màn Công cụ nói "vượt phần đã trả".
 */
function bucketOf(key, cents, pct, cycle, now) {
  const p = Number.isFinite(pct) ? Math.max(0, pct) : null;
  const ceilCents = cents == null || p == null ? null : ceilingFrom(cents, p);
  const used = p == null ? null : Math.max(0, Math.min(100, p));
  return {
    key,
    used,
    remaining: used == null ? null : 100 - used,
    resetsAt: cycle.endAt,
    resetsInMs: cycle.resetsInMs,
    expired: cycle.endAt != null && cycle.endAt <= now,
    windowMs: cycle.windowMs,
    elapsedFrac: cycle.elapsedFrac,
    forecast: used == null ? { known: false, reason: 'unknown' } : forecastOf(used, cycle.endAt, cycle.windowMs, now),
    cents: cents ?? null,
    ceilCents,
    // Trần là số SUY RA, không phải số server gửi. Giao diện cần biết để nói đúng mức
    // chắc chắn của nó — và để đừng bao giờ hiện trần mà giấu mất phần trăm gốc.
    derived: ceilCents != null,
  };
}

/**
 * Nhịp làm việc trong editor, theo ngày — `GetUserAnalytics`.
 *
 * Trục HOÀN TOÀN khác với mọi thứ còn lại của màn Token: cả Claude lẫn Antigravity đều chỉ
 * đo được thứ **model sinh ra**, còn ở đây Cursor đếm thứ **thật sự vào file** — dòng thêm,
 * dòng bị nhận, số lần Tab hiện ra so với số lần được nhận. Đó là phép chia duy nhất trong
 * cả dashboard nói được về CHẤT: gợi ý nhiều mà bị bỏ nhiều thì không phải làm được nhiều.
 *
 * Xin 90 ngày, server trả về bao nhiêu thì lấy bấy nhiêu (đo được: 80). Không tự cắt lại
 * theo một ngưỡng của mình — chỗ nào server còn dữ liệu thì đó là dữ liệu thật.
 *
 * Hàm thuần, và mọi trường đọc phòng thủ đúng như phần hạn mức: đây vẫn là RPC nội bộ.
 */
export function parseCursorAnalytics(body) {
  const rows = Array.isArray(body?.dailyMetrics) ? body.dailyMetrics : [];
  const exts = new Map();
  const days = rows
    .map((d) => {
      const day = n(d?.date);
      if (!day) return null;
      for (const e of Array.isArray(d?.extensionUsage) ? d.extensionUsage : []) {
        const name = String(e?.name ?? '').trim();
        if (name) exts.set(name, (exts.get(name) ?? 0) + n(e?.count));
      }
      return {
        at: day,
        added: n(d?.linesAdded),
        deleted: n(d?.linesDeleted),
        // "Được nhận" là con số đáng đọc; "gợi ý ra" chỉ là mẫu số của nó.
        accepted: n(d?.acceptedLinesAdded),
        acceptedDeleted: n(d?.acceptedLinesDeleted),
        applies: n(d?.totalApplies),
        accepts: n(d?.totalAccepts),
        tabsShown: n(d?.totalTabsShown),
        tabsAccepted: n(d?.totalTabsAccepted),
      };
    })
    .filter(Boolean)
    .sort((a, b) => a.at - b.at);

  if (!days.length) return null;
  const sum = (k) => days.reduce((t, d) => t + d[k], 0);
  return {
    days,
    from: days[0].at,
    to: days.at(-1).at,
    totals: {
      added: sum('added'),
      accepted: sum('accepted'),
      applies: sum('applies'),
      accepts: sum('accepts'),
      tabsShown: sum('tabsShown'),
      tabsAccepted: sum('tabsAccepted'),
    },
    exts: [...exts.entries()].map(([name, count]) => ({ name, count })).sort((a, b) => b.count - a.count),
  };
}

/**
 * Phép chia tiền theo nhóm có đang cãi phần trăm server gửi không.
 *
 * Làm tròn về đô KHÔNG bắt được ca chia sai: ngày 11/10 nhóm gọi tên ôm nhầm $99 trên 45%,
 * chia ra $219,95 — lệch $220 có 0,02%, lọt qua ngưỡng 1% của `ceilingFrom` như một số thật.
 * Thứ bắt được nó là hai ràng buộc mà một phép chia đúng luôn thoả:
 *
 * - nhóm nào có phần trăm thì phải có tiền, và ngược lại;
 * - hai trần nhóm cộng lại bằng trần tổng (sai số $1 cho phép làm tròn).
 *
 * Trượt một trong hai thì bỏ CẢ HAI trần nhóm: chia sai một bên là bên kia sai theo.
 * Phần trăm của từng nhóm vẫn còn, vì đó là số server gửi thẳng.
 */
function splitBroken(total, auto, named) {
  const groups = [auto, named];
  if (groups.some((b) => b.cents == null)) return false;
  const lopsided = groups.some((b) => ((b.used ?? 0) >= MIN_PCT && b.cents <= 0) || (b.used === 0 && b.cents >= 1));
  if (lopsided) return true;
  if (total.ceilCents == null || groups.some((b) => b.ceilCents == null)) return false;
  return Math.abs(auto.ceilCents + named.ceilCents - total.ceilCents) > 100;
}

/** ISO 8601 (Timestamp của protobuf qua JSON) → mili-giây; rác thì `null`. */
function isoMs(v) {
  if (typeof v !== 'string') return null;
  const t = Date.parse(v);
  return Number.isFinite(t) ? t : null;
}

/**
 * Hạn mức tuần của Grok Bot — `GetSandUsageStatus`. Hàm thuần.
 *
 * Grok Bot là app của chính Anysphere (bundle `com.anysphere.sand`, "sand" là tên mã), đi
 * kèm mọi gói Cursor trả phí. Hạn mức của nó **không nằm trong** `GetCurrentPeriodUsage`:
 * đó là một quỹ riêng tính theo TUẦN, reset theo mốc của riêng nó chứ không theo chu kỳ
 * tháng. Cùng service, cùng token, nên nó đi chung lượt gọi với Cursor thay vì thành một
 * collector thứ tư.
 *
 * Tên RPC và các trường đọc từ chính app Grok Bot 0.68.1 (`fetchSandWeeklyUsage` trong
 * `main-app.cjs`): `usagePercent`, `currentPeriodStart`, `nextResetTimestampUtc`. Server
 * gửi CẢ mốc mở lẫn mốc reset, nên độ dài cửa sổ là số đo chứ không phải hằng số đoán như
 * khung 5 giờ / 7 ngày của Claude.
 *
 * App trả `null` ở hai ca và dashboard theo đúng hai ca đó: tài khoản dùng quỹ chung của
 * Enterprise (phần trăm cá nhân không có nghĩa), hoặc server không gửi phần trăm.
 *
 * Hết quỹ tuần thì Grok Bot DỪNG, trừ khi bật on-demand — khi đó nó chạy tiếp và tính tiền
 * qua Cursor. `onDemand` cho giao diện chọn đúng chữ: "ngồi không" hay "vượt phần đã trả".
 */
export function parseSandUsage(body, now = Date.now()) {
  if (!body || typeof body !== 'object' || body.usesPooledEnterpriseAllowance === true) return null;
  const pct = Number(body.usagePercent);
  if (body.usagePercent == null || !Number.isFinite(pct)) return null;
  const used = Math.max(0, Math.min(100, pct));
  const resetsAt = isoMs(body.nextResetTimestampUtc);
  const startAt = isoMs(body.currentPeriodStart);
  const windowMs = resetsAt != null && startAt != null && resetsAt > startAt ? resetsAt - startAt : null;
  return {
    key: 'grokbot-weekly',
    used,
    remaining: 100 - used,
    startAt,
    resetsAt,
    resetsInMs: resetsAt == null ? null : resetsAt - now,
    expired: resetsAt != null && resetsAt <= now,
    windowMs,
    elapsedFrac: windowMs == null ? null : Math.max(0, Math.min(1, (now - startAt) / windowMs)),
    forecast: forecastOf(used, resetsAt, windowMs, now),
    onDemand: body.onDemandSettings?.enabled === true,
    plan: typeof body.grokPlanLabel === 'string' && body.grokPlanLabel ? body.grokPlanLabel : null,
  };
}

/**
 * Bóc các phản hồi thành trạng thái hạn mức Cursor. Hàm thuần, test được.
 *
 * `agg`, `an` và `sand` đều được phép vắng: cái đầu chỉ thêm phần chia theo model, cái thứ hai
 * thêm nhịp làm việc trong editor, cái cuối thêm hạn mức tuần của Grok Bot. Thiếu cái nào
 * thì mất đúng phần đó, không mất hạn mức — nên một lượt gọi hỏng không kéo theo lượt kia.
 */
export function parseCursorUsage(body, agg, at, now = Date.now(), an = null, sand = null) {
  if (!body || typeof body !== 'object') return { ok: false, reason: 'broken' };
  const pu = body.planUsage;
  if (!pu || typeof pu !== 'object') return { ok: false, reason: 'empty' };

  const totalCents = Number.isFinite(Number(pu.totalSpend)) ? n(pu.totalSpend) : null;
  if (totalCents == null) return { ok: false, reason: 'empty' };

  // Một model thuộc nhóm tự chọn khi `autoBucketModels` liệt kê nó HOẶC hàng của nó mang
  // `tier: 2`. Từng tin riêng danh sách, và danh sách ấy CŨ: ngày 11/10 nó chỉ có grok-4.5,
  // còn grok-4.6/4.7 ($79 trong chu kỳ) mang tier 2 nhưng vắng mặt. Kết quả là nhóm tự chọn
  // về $0 trên 17,5%, nhóm gọi tên phình lên $220 thay vì $45. Tier xếp đúng cả hai: trần
  // suy ra $450 + $45 = $495, khớp trần tổng tới từng đô.
  const autoSet = new Set(Array.isArray(body.autoBucketModels) ? body.autoBucketModels : []);
  const rows = Array.isArray(agg?.aggregations) ? agg.aggregations : [];
  const models = rows
    .map((r) => {
      const auto = autoSet.has(r?.modelIntent) || r?.tier === 2;
      return {
        model: String(r?.modelIntent ?? '—'),
        auto,
        inTok: n(r?.inputTokens),
        out: n(r?.outputTokens),
        cr: n(r?.cacheReadTokens),
        cw: n(r?.cacheWriteTokens),
        cents: Number.isFinite(Number(r?.totalCents)) ? n(r.totalCents) : 0,
      };
    })
    .sort((a, b) => b.cents - a.cents);

  // Chia tiền theo nhóm chỉ làm được khi có bảng model. Không có thì hai nhóm vẫn còn
  // phần trăm (server gửi thẳng), chỉ mất trần — đúng thứ tự ưu tiên đã nói ở đầu file.
  const split = models.length
    ? models.reduce(
        (acc, m) => {
          acc[m.auto ? 'auto' : 'named'] += m.cents;
          return acc;
        },
        { auto: 0, named: 0 },
      )
    : null;

  const startAt = n(body.billingCycleStart) || null;
  const endAt = n(body.billingCycleEnd) || null;
  const windowMs = startAt && endAt ? endAt - startAt : null;
  const cycle = {
    startAt,
    endAt,
    windowMs,
    resetsInMs: endAt == null ? null : endAt - now,
    // Phần chu kỳ đã trôi qua — mốc "tiêu đều" để so với phần trăm đã tiêu. Đây là
    // SỰ THẬT ĐO ĐƯỢC, không phải ngoại suy.
    elapsedFrac: !windowMs || startAt == null ? null : Math.max(0, Math.min(1, (now - startAt) / windowMs)),
  };

  const total = bucketOf('total', totalCents, Number(pu.totalPercentUsed), cycle, now);
  const auto = bucketOf('auto', split?.auto ?? null, Number(pu.autoPercentUsed), cycle, now);
  const named = bucketOf('named', split?.named ?? null, Number(pu.apiPercentUsed), cycle, now);
  if (splitBroken(total, auto, named)) {
    for (const b of [auto, named]) {
      b.ceilCents = null;
      b.derived = false;
    }
  }

  const ageMs = Math.max(0, now - at);
  return {
    ok: true,
    source: 'api',
    at,
    ageMs,
    stale: ageMs > CURSOR_STALE_MS,
    cycle,
    total,
    auto,
    named,
    grokBot: parseSandUsage(sand, now),
    models,
    tokens: agg
      ? {
          inTok: n(agg.totalInputTokens),
          out: n(agg.totalOutputTokens),
          cr: n(agg.totalCacheReadTokens),
          cw: n(agg.totalCacheWriteTokens),
        }
      : null,
    // Tiền thưởng thêm ngoài phần đã mua. Không phải hạn mức, nên nó không vào nhóm nào —
    // chỉ là một dòng ghi chú giải thích vì sao tiêu vượt $20 mà vẫn chưa bị chặn.
    bonusCents: Number.isFinite(Number(pu.bonusSpend)) ? n(pu.bonusSpend) : null,
    planCents: Number.isFinite(Number(pu.includedSpend)) ? n(pu.includedSpend) : null,
    analytics: parseCursorAnalytics(an),
  };
}

/**
 * Token đăng nhập, đọc từ SQLite của Cursor.
 *
 * `mode=ro` chứ không chép file: `state.vscdb` ở đây nặng ~124MB và Cursor để chế độ WAL,
 * nên đọc song song trong lúc nó đang ghi là hợp lệ. **Không dùng `immutable=1`** — cờ đó
 * bỏ qua WAL, nghĩa là đọc trúng token cũ ngay sau khi Cursor làm mới đăng nhập.
 *
 * Giá trị đọc ra không bao giờ đi vào log hay payload, kể cả khi hỏng.
 *
 * Trả `{ token }` hoặc `{ reason }`. Hai lý do hỏng dẫn tới hai việc khác nhau: `no-auth`
 * là chưa đăng nhập Cursor, còn `no-keychain` là token có đó nhưng macOS không cho đọc
 * khoá giải mã. Gộp chung thì màn hình bảo người dùng đi đăng nhập lại một tài khoản
 * vẫn đang đăng nhập.
 */
/** Email tài khoản Cursor (`cursorAuth/cachedEmail`), chỉ để hiện cạnh tên gói. Không có thì `null`. */
export async function readCursorEmail() {
  const out = await run(
    'sqlite3',
    [`file:${CURSOR_STATE_DB}?mode=ro`, "select value from ItemTable where key='cursorAuth/cachedEmail'"],
    { timeout: 5000 },
  ).catch(() => '');
  const e = String(out).trim();
  return e.includes('@') ? e : null;
}

export async function readCursorAuth() {
  const out = await run(
    'sqlite3',
    [`file:${CURSOR_STATE_DB}?mode=ro`, "select value from ItemTable where key='cursorAuth/accessToken'"],
    { timeout: 5000 },
  );
  const stored = out.trim();
  // Chưa đăng nhập hay `sqlite3` vắng mặt đều rơi về chuỗi rỗng ở đây — cả hai là "không
  // có token". Ca "chưa cài Cursor" thì `cursorInstalled` đã bắt trước, vì nó cần một câu
  // trả lời KHÁC hẳn: không có gì để nói.
  if (!stored) return { reason: 'no-auth' };
  // Bản cũ lưu token trần, nên vẫn nhận token trần.
  if (!stored.startsWith(SAFE_STORAGE_PREFIX)) return jwtOrNoAuth(stored);

  let key = await safeStorageKey();
  if (!key) return { reason: 'no-keychain' };
  let tok = decryptSafeStorage(stored, key);
  // Khoá đã nhớ có thể cũ: cài lại Cursor là nó sinh khoá mới trong Keychain. Đọc lại một lần.
  if (tok == null) {
    keyPromise = null;
    key = await safeStorageKey();
    if (!key) return { reason: 'no-keychain' };
    tok = decryptSafeStorage(stored, key);
  }
  return tok == null ? { reason: 'no-auth' } : jwtOrNoAuth(tok);
}

// Ba đoạn ngăn bằng dấu chấm = còn là JWT.
const jwtOrNoAuth = (tok) => (tok.split('.').length === 3 ? { token: tok } : { reason: 'no-auth' });

/**
 * Token trong `state.vscdb` giờ được mã hoá bằng `safeStorage` của Electron và mang
 * tiền tố này. Đo ngày 20/11/2026 trên Cursor 3.30.14: trước đó token là JWT trần, giờ là
 * chuỗi một đoạn bắt đầu bằng tiền tố dưới đây, nên phép thử "ba đoạn" cũ loại nó và cả
 * khối Cursor lẫn quỹ Grok Bot đứng ở `no-auth` từ 02/11.
 */
const SAFE_STORAGE_PREFIX = 'cursor-safe-storage:v1:';

/**
 * Mục Keychain giữ mật khẩu của `safeStorage`. Electron đặt tên theo app: service
 * "Cursor Safe Storage", account "Cursor Key".
 */
const SAFE_STORAGE_SERVICE = 'Cursor Safe Storage';

let keyPromise = null; // Promise<Buffer|null>, nhớ suốt đời tiến trình khi đọc được

/**
 * Khoá AES suy ra từ mật khẩu trong Keychain. Đọc Keychain đúng một lần mỗi tiến trình:
 * mật khẩu này không đổi, còn `security` thì mỗi lượt tốn vài chục mili-giây.
 *
 * Lần đầu macOS hỏi quyền cho `/usr/bin/security`; người dùng cần bấm "Always Allow".
 * Server chạy nền chỉ chờ 5 giây, nên hộp thoại hiện lúc không ai ngồi máy thì lượt đó
 * ra `no-keychain` và thử lại sau một nhịp lùi.
 */
function safeStorageKey() {
  keyPromise ??= run('security', ['find-generic-password', '-s', SAFE_STORAGE_SERVICE, '-w'], {
    timeout: 5000,
  }).then((out) => {
    const password = out.trim();
    if (!password) {
      keyPromise = null; // bị từ chối hay hết giờ thì lượt sau hỏi lại
      return null;
    }
    // Cách dẫn khoá của Chromium trên macOS, mà `safeStorage` của Electron dùng lại.
    return crypto.pbkdf2Sync(password, 'saltysalt', 1003, 16, 'sha1');
  });
  return keyPromise;
}

/**
 * Giải mã một giá trị mang `SAFE_STORAGE_PREFIX`. Phần thuần, tách ra để test được mà
 * không đụng Keychain thật.
 *
 * Sau tiền tố là base64 của blob `v10` + AES-128-CBC, IV là 16 dấu cách. Blob không mang
 * `v10` hoặc giải mã hỏng thì trả `null`, không ném.
 */
export function decryptSafeStorage(stored, key) {
  try {
    const blob = Buffer.from(stored.slice(SAFE_STORAGE_PREFIX.length), 'base64');
    if (blob.subarray(0, 3).toString('latin1') !== 'v10') return null;
    const d = crypto.createDecipheriv('aes-128-cbc', key, Buffer.alloc(16, 0x20));
    return Buffer.concat([d.update(blob.subarray(3)), d.final()]).toString('utf8');
  } catch {
    return null;
  }
}

/**
 * Máy này có Cursor không — hỏi trước khi hỏi token.
 *
 * "Chưa cài" và "cài rồi mà chưa đăng nhập" là hai câu chuyện khác nhau tới mức phải ra
 * hai kết cục khác nhau trên màn hình: câu sau là việc bạn có thể làm (đăng nhập rồi số
 * hiện ra), câu trước thì Cursor không phải công cụ của bạn và cả khối đó chỉ là chỗ
 * trống chiếm nửa hàng. Trước đây cả hai cùng ra `no-auth`.
 *
 * Probe là chính file SQLite mà lượt đọc token sẽ mở — không phải thư mục ứng dụng: máy
 * gỡ Cursor thường còn lại `~/Library/Application Support/Cursor` rỗng, mà cái vỏ rỗng đó
 * thì đúng nghĩa là chưa cài.
 */
async function cursorInstalled() {
  return fs
    .access(CURSOR_STATE_DB)
    .then(() => true)
    .catch(() => false);
}

/**
 * Hạn của token, nếu đọc được.
 *
 * Trên máy này `exp` rơi vào **năm 2107** — Cursor phát token sống gần trăm năm, nên nhánh
 * `token-expired` gần như không bao giờ chạy. Vẫn giữ, vì nó rẻ và vì ngày Cursor đổi sang
 * token ngắn hạn thì đây là chỗ duy nhất chặn được một chuỗi 401 lặp vô ích.
 */
function jwtExpMs(tok) {
  try {
    const p = JSON.parse(Buffer.from(tok.split('.')[1], 'base64url').toString('utf8'));
    return typeof p?.exp === 'number' ? p.exp * 1000 : null;
  } catch {
    return null;
  }
}

/** Một lượt RPC. Không bao giờ ném. */
export async function post(method, token, now, payload = {}) {
  try {
    const res = await fetch(`${CURSOR_API_BASE}/${method}`, {
      method: 'POST',
      headers: {
        authorization: `Bearer ${token}`,
        'content-type': 'application/json',
        // Bắt buộc với giao thức Connect. Thiếu header này thì server đáp 400 kèm một
        // thông báo về protocol version, nghe không hề giống lỗi thiếu header.
        'connect-protocol-version': '1',
        accept: 'application/json',
        'user-agent': 'now-dashboard',
      },
      body: JSON.stringify(payload),
      // Trang sự kiện 1.000 dòng nặng ~476KB và mất ~1,6 giây; 8 giây đủ rộng cho nó mà
      // vẫn không để một lượt treo giữ chân cả lượt quét.
      signal: AbortSignal.timeout(15_000),
    });
    if (!res.ok) {
      const detail = await res.text().catch(() => '');
      console.warn(`[cursor] ${res.status} ${method} — ${detail.slice(0, 300)}`);
      return { ok: false, reason: 'http', status: res.status };
    }
    return { ok: true, body: await res.json() };
  } catch (err) {
    return { ok: false, reason: err?.name === 'TimeoutError' ? 'timeout' : 'network' };
  }
}

async function fetchFresh(now) {
  calls += 1;
  if (!(await cursorInstalled())) return { ok: false, reason: 'not-installed' };
  const { token, reason } = await readCursorAuth();
  if (!token) return { ok: false, reason };
  const exp = jwtExpMs(token);
  if (exp != null && exp <= now) return { ok: false, reason: 'token-expired' };

  // Bốn lượt song song, và ba lượt phụ được phép hỏng riêng: bảng model, nhịp editor và quỹ
  // Grok Bot đều là phần thêm, hạn mức là phần chính. Trói chúng vào nhau thì một lượt 500
  // của bảng model xoá luôn cả hạn mức khỏi màn hình.
  const span = { startDate: String(now - CURSOR_ANALYTICS_DAYS * 86400_000), endDate: String(now) };
  const [period, agg, an, sand] = await Promise.all([
    post('GetCurrentPeriodUsage', token, now),
    post('GetAggregatedUsageEvents', token, now),
    post('GetUserAnalytics', token, now, span),
    post('GetSandUsageStatus', token, now),
  ]);
  if (!period.ok) return period;
  return {
    ok: true,
    at: now,
    body: period.body,
    agg: agg.ok ? agg.body : null,
    an: an.ok ? an.body : null,
    sand: sand.ok ? pickSand(sand.body) : null,
  };
}

/**
 * Giữ đúng mấy trường `parseSandUsage` đọc. Phản hồi gốc còn chở link thanh toán và một
 * `dashboardUrl` mang mã tài khoản; thứ đó không có việc gì trong ảnh chụp trên đĩa.
 */
function pickSand(b) {
  if (!b || typeof b !== 'object') return null;
  return {
    usagePercent: b.usagePercent ?? null,
    currentPeriodStart: b.currentPeriodStart ?? null,
    nextResetTimestampUtc: b.nextResetTimestampUtc ?? null,
    usesPooledEnterpriseAllowance: b.usesPooledEnterpriseAllowance === true,
    onDemandSettings: { enabled: b.onDemandSettings?.enabled === true },
    grokPlanLabel: typeof b.grokPlanLabel === 'string' ? b.grokPlanLabel : null,
  };
}

async function readCache() {
  try {
    const snap = JSON.parse(await fs.readFile(CURSOR_API_CACHE, 'utf8'));
    return typeof snap?.at === 'number' && snap.body ? snap : null;
  } catch {
    return null;
  }
}

/** Ghi tạm rồi đổi tên — đọc trúng lúc đang ghi thì thấy bản cũ nguyên vẹn. */
async function writeCache(snap) {
  const tmp = `${CURSOR_API_CACHE}.${process.pid}`;
  try {
    await fs.mkdir(path.dirname(CURSOR_API_CACHE), { recursive: true });
    await fs.writeFile(tmp, JSON.stringify(snap));
    await fs.rename(tmp, CURSOR_API_CACHE);
  } catch {
    await fs.rm(tmp, { force: true }).catch(() => {});
  }
}

/**
 * Hai tầng, xuống dần theo độ tươi: endpoint → ảnh chụp endpoint gần nhất.
 *
 * Không có tầng thứ ba như Claude: Cursor không để lại dấu vết nào trên đĩa để đỡ.
 */
export async function collectCursor({ now = Date.now(), watched = true } = {}) {
  if (!memo) memo = await readCache();
  if (memo && now - memo.at < CURSOR_TTL_MS) {
    return { ...parseCursorUsage(memo.body, memo.agg, memo.at, now, memo.an, memo.sand), calls };
  }

  const attempt = !watched
    ? { ok: false, reason: 'idle' }
    : now < blockUntil
      ? blockFail
      : await fetchFresh(now);

  if (attempt.ok) {
    memo = { at: attempt.at, body: attempt.body, agg: attempt.agg, an: attempt.an, sand: attempt.sand };
    blockUntil = 0;
    blockFail = null;
    writeCache(memo);
    return { ...parseCursorUsage(memo.body, memo.agg, memo.at, now, memo.an, memo.sand), calls };
  }

  if (watched && now >= blockUntil) {
    blockUntil = now + (BACKOFF_MS[attempt.reason] ?? 60_000);
    blockFail = attempt;
  }

  const why = {
    calls,
    ...(attempt.reason === 'idle'
      ? {}
      : { degraded: attempt.reason, ...(attempt.status ? { status: attempt.status } : {}) }),
  };
  if (memo) return { ...parseCursorUsage(memo.body, memo.agg, memo.at, now, memo.an, memo.sand), ...why };
  return { ok: false, reason: attempt.reason, ...why };
}
