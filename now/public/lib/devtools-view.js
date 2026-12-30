/**
 * Tab NOW trong popover của Dev Tools (devtools/ ở gốc repo): cùng nội dung với popover
 * thanh menu cũ, bày lại cho một khung RỘNG 824×600 thay vì một cột 360pt.
 *
 * Vì sao là một view riêng chứ không phải `popoverView` với `width: 824`: ở 360pt mọi thứ
 * phải xếp dọc và giấu sau hai tab (Việc / Token), vì cửa sổ ấy mở ra để liếc. Ở 824pt thì
 * cả hai tab đứng được cạnh nhau, và một cái tab giấu nửa số liệu khi chỗ còn thừa là bắt
 * người đọc bấm cho một thứ đáng ra đã hiện sẵn.
 *
 * Mọi luật vẫn ở chỗ cũ: thanh hạn mức, màu bỏ phí, câu quản gia đều gọi thẳng các hàm của
 * `menubar-view.js` và `quota.js`. File này chỉ quyết BỐ CỤC.
 */
import { html, ago, clock } from './dom.js';
import { t } from './i18n.js';
import { phaseOf } from './petmath.js';
import { lifeClock } from './pet.js';
import { briefing, toolWindows } from './butler.js';
import { windowsOf, verdictOf, stripRows, spentText, cardText, quotaBar, usedText, stamp, wasteOf, pctText, forecastTip, barColor } from './quota.js';
import { parseTip } from './tip.js';
import { scene, saying, quotaNote, WORK_TONE } from './menubar-view.js';
import { surfaceIcon } from './surface.js';

/** Bề rộng cột trái: đúng khổ mà khung cảnh quản gia và thanh hạn mức được vẽ cho (360pt trừ lề thẻ). */
const SIDE_W = 330;

/** Tiêu đề thẻ viết hoa kiểu câu: vài nhãn mượn của popover cũ viết thường ("hạn mức Claude"). */
const cap = (s) => s.charAt(0).toUpperCase() + s.slice(1);

function card(title, body, { count, cls = '', tools = '' } = {}) {
  return html`<section class="dt-card ${cls}">
    <h2 class="dt-h">${cap(title)}${count ? html`<span class="dt-count">${count}</span>` : ''}${tools}</h2>
    ${body}
  </section>`;
}

/**
 * Ô đầu trang Tổng quan: chính nhân vật Buddy người dùng đã chọn, nét mặt theo hạn mức tuần
 * của Claude, kèm một câu dễ hiểu. Dev Tools vẽ sẵn bốn nét mặt (`window.BUDDY_ART`) vì trang
 * không tự vẽ được nhân vật; mở bằng trình duyệt thường thì không có, và ô quản gia cũ hiện thay.
 */
export function budMood(w) {
  const v = verdictOf(w);
  if (v === 'over') return 'worried';
  if (v === 'full') return 'curious';
  if (v === 'unknown') return 'sleepy';
  return 'happy';
}

export function budLine(w) {
  if (!w) return { head: t('dt.budNone'), tail: '', tone: 'mute' };
  const v = verdictOf(w);
  const head = t('dt.budWeek', { p: pctText(w.used) });
  if (v === 'over') {
    const ms = w.forecast?.exhaustInMs;
    return { head, tail: ms != null ? t('dt.budOver', { in: ago(ms) }) : t('dt.budFull'), tone: 'warn' };
  }
  if (v === 'full') return { head, tail: t('dt.budFull'), tone: 'ok' };
  if (v === 'rolled') return { head, tail: t('dt.budRolled'), tone: 'ok' };
  if (v === 'unknown') return { head, tail: t('dt.budUnknown'), tone: 'mute' };
  return { head, tail: t('dt.budOk'), tone: 'ok' };
}

function budHero(s, phase) {
  const art = globalThis.BUDDY_ART;
  if (!art?.moods || typeof art.moods !== 'object') return '';
  const rows = windowsOf(s?.quota);
  const w = (rows.find((r) => r.key === 'seven') ?? rows[0])?.w ?? null;
  const mood = w ? budMood(w) : 'sleepy';
  const src = art.moods[mood] || art.moods.happy || Object.values(art.moods)[0];
  if (!src) return '';
  const line = budLine(w);
  return html`<section class="dt-card dt-bud sky-${phase}">
    <div class="dt-bud-stage"><img class="dt-bud-img mood-${mood}" src="${src}" alt="" aria-hidden="true"></div>
    <p class="dt-bud-say tone-${line.tone}"><i class="dt-dot" aria-hidden="true"></i><span><b>${line.head}</b>${line.tail ? html` · ${line.tail}` : ''}</span></p>
  </section>`;
}

/**
 * Link mở một phiên Claude Code NHÁP trong app Claude, ở đúng thư mục và có sẵn câu lệnh.
 * Nháp chứ không chạy: người dùng đọc lại rồi tự bấm gửi, nên một nút bấm nhầm không làm
 * gì cả. (Route của app Claude: `claude://code/new?q=…&folder=…`.)
 */
export function claudeNew(cwd, q) {
  const p = new URLSearchParams();
  if (q) p.set('q', q);
  if (cwd) p.set('folder', cwd);
  return `claude://code/new?${p}`;
}

/** Mở lại đúng phiên đang có trong app Claude (`ccdId` = `local_…`). */
export const claudeSession = (ccdId) => `claude://code/continue?session=${encodeURIComponent(ccdId)}`;

/** Khoá nhận diện một việc: đổi chữ (việc khác, số khác) là một việc mới. */
export const leadId = (w) => w.id ?? `${w.key}:${w.text}`;

/**
 * Việc thành HÀNH ĐỘNG: mỗi loại một nút chính làm được ngay, đọc thôi không đủ.
 * `go` = link mở Claude; `copy` = chép vào clipboard; `answer` = ô trả lời quyết định.
 */
export function leadActions(w) {
  const a = w.action ?? {};
  switch (w.key) {
    case 'hot':
    case 'soon':
      return w.subject?.id
        ? { answer: { id: w.subject.id, cwd: w.cwd } }
        : { main: { label: t('dt.discuss'), go: claudeNew(w.cwd, w.subject?.question || w.subject?.title) } };
    case 'stale':
      return { main: { label: t('dt.update', { name: w.place }), go: claudeNew(w.cwd, '/now update') } };
    case 'tmp':
      return {
        main: { label: t('dt.moveWt'), go: claudeNew(w.cwd, t('dt.moveWtPrompt', { path: w.worktree })) },
        alt: { label: t('dt.copyCmd'), copy: a.copy },
      };
    case 'nudge':
      return { main: { label: t('dt.copyMsg'), copy: a.copy } };
    case 'lead':
      return { main: { label: t('dt.resume', { name: w.place }), go: claudeNew(w.cwd, a.copy) } };
    case 'wait':
      return w.sess.ccdId
        ? { main: { label: t('dt.openSess'), go: claudeSession(w.sess.ccdId) } }
        : { main: { label: t('dt.copyResume'), copy: w.sess.resumeCmd } };
    default:
      return { main: { label: t('dt.makeBoard'), go: claudeNew(null, '/now update') } };
  }
}

function actBtn(x, cls, key) {
  return x.go
    ? html`<button type="button" class="${cls}" data-go="${x.go}" data-lead="${key}">${x.label}</button>`
    : html`<button type="button" class="${cls}" data-copy="${x.copy}" data-lead="${key}">${x.label}</button>`;
}

function answerForm(w, ans, ui) {
  const d = w.subject ?? {};
  const q = d.question || '';
  const discuss = claudeNew(ans.cwd, t('dt.discussPrompt', { id: ans.id, question: q || d.title || '' }));
  return html`<div class="dt-dec">
      ${d.title ? html`<p class="dt-dec-t">${d.title}</p>` : ''}
      ${q ? html`<p class="dt-dec-q">${q}</p>` : ''}
      ${d.blocks ? html`<p class="dt-dec-b"><b>${t('dt.blocks')}:</b> ${d.blocks}</p>` : ''}
    </div>
    <form class="dt-answer" data-decide="${ans.id}" data-cwd="${ans.cwd ?? ''}" data-lead="${leadId(w)}">
      <textarea class="dt-in" name="answer" rows="2" autocomplete="off" title="${t('dt.enterHint')}"
        placeholder="${t('dt.answerPh')}" aria-label="${t('dt.answerAria', { id: ans.id })}">${ui.draft ?? ''}</textarea>
      <div class="dt-acts">
        <button type="submit" class="dt-go"${(ui.draft ?? '').trim() ? '' : ' disabled'}>${t('dt.decide')}</button>
        <button type="button" class="dt-btn dt-alt" data-go="${discuss}">${t('dt.discuss')}</button>
      </div>
    </form>`;
}

/**
 * Khung lớn (cột phải) là màn làm việc chính: hạn mức hay việc tiếp theo. Thẻ còn lại đứng
 * nhỏ dưới quản gia, kèm nút ⤢ đưa nó sang khung lớn — hai thẻ đổi chỗ cho nhau.
 */
const MAIN_OF = { quota: 'task', task: 'quota' };

function swapBtn(to) {
  const label = t(to === 'task' ? 'dt.growTask' : 'dt.growQuota');
  return html`<button type="button" class="dt-icon dt-swap" data-main="${to}" aria-label="${label}" title="${label}">⤢</button>`;
}

/** Thẻ việc: MỘT việc mỗi lần, kèm nút làm luôn; "›" sang việc kế. */
function taskCard(leads, ui, swap) {
  const all = leads.filter((w) => !ui.done?.has(leadId(w)));
  const tail = swap ? swapBtn('task') : '';
  if (!all.length) {
    return card(t('dt.next'), html`<p class="dt-none">${t('dt.allDone')}</p>`, {
      cls: 'dt-fill', tools: tail ? html`<span class="dt-tools">${tail}</span>` : '',
    });
  }
  const i = ((ui.idx ?? 0) % all.length + all.length) % all.length;
  const w = all[i];
  const key = leadId(w);
  const acts = leadActions(w);
  const flash = ui.flash?.lead === key ? ui.flash.text : '';
  const pager = all.length > 1
    ? html`<span class="dt-pager-n">${i + 1}/${all.length}</span>
        <button type="button" class="dt-icon" data-step="1" aria-label="${t('dt.skip')}" title="${t('dt.skip')}">›</button>`
    : '';
  const tools = pager || tail ? html`<span class="dt-tools">${pager}${tail}</span>` : '';
  return html`<section class="dt-card dt-fill dt-task tone-${WORK_TONE[w.tone] ?? 'later'}">
    <h2 class="dt-h">${t('dt.next')}${tools}</h2>
    <p class="dt-task-t"><i class="dt-dot" aria-hidden="true"></i><span>${w.text}</span></p>
    ${acts.answer
      ? answerForm(w, acts.answer, ui)
      : html`${w.why ? html`<p class="dt-why">${w.why}</p>` : ''}
        <div class="dt-acts">
          ${actBtn(acts.main, 'dt-go', key)}
          ${acts.alt ? actBtn(acts.alt, 'dt-btn dt-alt', key) : ''}
        </div>`}
    <p class="dt-flash" role="status">${flash}</p>
  </section>`;
}

/**
 * Phiên Claude đang chờ bạn trả lời, dưới dạng việc: cũng là một thứ cần bạn, nên đứng
 * chung hàng với các việc khác thay vì chiếm một thẻ riêng. Mới chờ đứng trước.
 */
function waitingLeads(s) {
  return (s?.sessions ?? [])
    .filter((x) => !x.sleeping && x.status !== 'busy')
    .sort((a, b) => (a.humanIdleMs ?? a.idleMs ?? 0) - (b.humanIdleMs ?? b.idleMs ?? 0))
    .map((x) => ({
      id: `wait:${x.id}`,
      key: 'wait',
      tone: 'warn',
      text: t('dt.sessWait', { title: x.title || x.name || x.short, ago: ago(x.humanIdleMs ?? x.idleMs) }),
      why: x.folder,
      sess: x,
    }));
}

/** Việc nóng (quyết định chặn tay) trước, rồi phiên đang chờ, rồi phần còn lại. */
function allLeads(b, s) {
  const works = b.works ?? [];
  const hot = works.filter((w) => w.key === 'hot');
  return [...hot, ...waitingLeads(s), ...works.filter((w) => w.key !== 'hot')];
}

/* ── Hạn mức ─────────────────────────────────────────────────────────────────────────
 * Mỗi cửa sổ: tên (kèm tiền) và % trên một dòng, thanh chạy hết bề ngang, dưới là giờ
 * reset bên trái và nhãn cạn/bỏ phí bên phải. Khung lớn (container query trong
 * popover.css) dựng lại thành ba cột: tên+reset | thanh | %+nhãn. Hai cặp chữ là hai
 * khối riêng để tên dài xuống dòng không đẩy nhãn ra xa con số của nó.
 * Giờ ghi tới giờ (chỉ khi dưới một giờ mới ghi phút) và làm tròn XUỐNG: "1 ngày" khi thật ra là
 * 1 ngày 23 giờ thì đọc sai cả nhịp. */
const span = (ms) => {
  const all = Math.max(0, Math.floor(ms / 60000));
  return t('dt.span', { d: Math.floor(all / 1440), h: Math.floor((all % 1440) / 60), m: all % 60 });
};

const icon = (body) => html`<svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${body}</svg>`;
/** Vòng 300° theo chiều kim đồng hồ; mũi tên đối xứng quanh tiếp tuyến ở cuối cung. */
const RESET_ICON = icon(html`<path d="M20 12A8 8 0 1 1 16 5.07"/><path d="M15.41 1.95L16.52 5.37L13 6.12"/>`);
/** Kim đồng hồ đo chạm vạch: sắp cạn. */
const EXHAUST_ICON = icon(html`<path d="M4.9 19a9 9 0 1 1 14.2 0"/><path d="M12 14l4.5-4.5"/>`);
/** Vòng một phần tư liền, còn lại đứt: phần hạn mức để trống. */
const WASTE_ICON = icon(html`<path d="M12 3a9 9 0 0 1 9 9"/><path d="M21 12a9 9 0 0 1-9 9" stroke-dasharray="2 3"/><path d="M12 21a9 9 0 0 1-9-9" stroke-dasharray="2 3"/><path d="M3 12a9 9 0 0 1 9-9" stroke-dasharray="2 3"/>`);
const glyph = (svg, label) => html`<span class="dq-ic" role="img" aria-label="${label}">${svg}</span>`;

/** Câu một dòng: cửa sổ này là gì, hết thì chuyện gì xảy ra. */
function aboutOf(r) {
  if (r.key === 'five') return t('dt.qAboutFive');
  if (r.key === 'seven') return t('dt.qAboutSeven');
  if (r.key.startsWith('scoped-')) return t('dt.qAboutScoped', { model: r.short });
  if (r.key === 'cursor') return t('dt.qAboutCursor');
  return t('dt.qAboutAg', { name: r.win ?? r.short });
}

/**
 * Thẻ hover của một cửa sổ: hàng trên màn chỉ có con số và icon, người chưa quen không
 * biết "7 ngày" là gì hay vòng tròn đứt nghĩa là gì. Thẻ trả lời theo thứ tự người ấy
 * sẽ hỏi: cửa sổ này là gì → mình đang nhanh hay chậm (hai thanh so được bằng mắt) →
 * từng icon nghĩa là gì, kèm giờ cụ thể → số chi tiết.
 * Nằm ẩn trong hàng; popover.js chép nó ra một lớp phủ ở <body> lúc rê vào, vì thẻ
 * hạn mức là một container (container-type) nên con nó không thoát được khung cuộn.
 */
function quotaCard(r, issue) {
  const w = r.w;
  const f = w.forecast ?? {};
  const time = w.elapsedFrac == null || w.expired ? null : Math.round(w.elapsedFrac * 100);
  const used = w.used == null || w.expired ? null : Math.round(w.used);
  const gap = used == null || time == null ? null : w.used - w.elapsedFrac * 100;
  const pace = gap == null ? '' : Math.abs(gap) < 2 ? t('dt.qOnPace')
    : gap > 0 ? t('dt.qAhead', { gap: pctText(gap) }) : t('dt.qBehind', { gap: pctText(-gap) });
  const icons = [];
  if (issue === 'exhaust') icons.push([EXHAUST_ICON, t('dt.qExhaust'), t('dt.qAt', { span: `~${span(f.exhaustInMs)}`, at: stamp(f.exhaustAt) }), 'hot']);
  if (issue === 'waste') icons.push([WASTE_ICON, t('dt.qWaste'), t('dt.qWasteShort', { pct: pctText(Math.round(wasteOf(w))) }), '']);
  if (w.resetsInMs != null && !w.expired) icons.push([RESET_ICON, t('dt.qResetIn'), t('dt.qAt', { span: span(w.resetsInMs), at: stamp(w.resetsAt) }), '']);
  // Số chi tiết lấy đúng bảng của màn Token, bỏ những hàng thẻ này đã vẽ thành thanh và icon.
  const shown = new Set([t('quota.cUsed'), t('qf.rowAvg'), t('quota.cReset'), ...(issue === 'waste' ? [t('quota.cWaste')] : [])]);
  const rows = parseTip(forecastTip(r)).rows.filter((x) => !shown.has(x.k));
  // Thanh "đã dùng" mang đúng màu thanh trên hàng, để mắt nối được hai chỗ là một.
  const bar = (label, v, c) => html`<div class="qc-bar"><span class="qc-k">${label}</span>
    <span class="qc-track"><i style="--p:${Math.min(100, v)}%;--c:${c}"></i></span><b class="qc-v">${v}%</b></div>`;
  return html`<div class="dq-card-src" hidden>
    <div class="qc-h qc-${r.tone}">${r.label}</div>
    <p class="qc-about">${aboutOf(r)}</p>
    ${used != null ? html`<div class="qc-bars">
      ${bar(t('dt.qBarUsed'), used, barColor(w))}
      ${time != null ? bar(t('dt.qBarTime'), time, 'var(--faint)') : ''}
      ${pace ? html`<p class="qc-pace">${pace}</p>` : ''}
    </div>` : ''}
    ${icons.length ? html`<dl class="qc-icons">${icons.map(([svg, k, v, cls]) => html`<dt class="${cls}"><span class="dq-ic" aria-hidden="true">${svg}</span>${k}</dt><dd class="${cls}">${v}</dd>`)}</dl>` : ''}
    ${rows.length ? html`<dl class="qc-rows">${rows.map((x) => html`<dt>${x.k}</dt><dd class="${x.tone}">${x.v}</dd>`)}</dl>` : ''}
  </div>`;
}

function quotaIssue(w) {
  const f = w.forecast ?? {};
  if (f.willExhaust && f.exhaustInMs != null) {
    return html`<span class="dq-issue hot">${glyph(EXHAUST_ICON, t('dt.qExhaust'))}~${span(f.exhaustInMs)}</span>`;
  }
  const waste = Math.round(wasteOf(w));
  if (f.known && !w.expired && waste >= 50) {
    const pct = pctText(waste);
    return html`<span class="dq-issue">${glyph(WASTE_ICON, t('dt.qWaste'))}${pct}</span>`;
  }
  return null;
}

function quotaWin(r, o) {
  const w = r.w;
  const issue = quotaIssue(w);
  const money = spentText(w);
  const reset = w.resetsInMs == null ? '' : w.expired ? t('dt.qResetDone') : span(w.resetsInMs);
  // Nhãn "cạn sau" cạnh con số đã nói chuyện này; câu dài bên dưới chỉ là nói lại.
  const say = w.expired || w.forecast?.willExhaust ? '' : cardText(w);
  const kind = w.forecast?.willExhaust && w.forecast.exhaustInMs != null ? 'exhaust' : issue ? 'waste' : '';
  return html`<div class="dq-win tone-${r.tone}" data-qk="${r.key}" tabindex="0" role="group" aria-label="${r.label}: ${usedText(w)}">
    <span class="dq-l"><span class="dq-name">${r.win ?? r.short}${money ? html` <span class="dq-money">· ${money}</span>` : ''}</span>
      ${reset ? html`<span class="dq-meta">${glyph(RESET_ICON, t('dt.qResetIn'))}${reset}</span>` : ''}</span>
    <span class="dq-r"><span class="dq-used mb-win-used tone-${r.tone}">${usedText(w)}</span>${issue ?? ''}</span>
    <span class="dq-bar">${quotaBar(w, { labels: false, tall: true, est: o.est })}</span>
    ${say ? html`<span class="dq-say">${say}</span>` : ''}
    ${quotaCard(r, kind)}
  </div>`;
}

/** Tên nhóm nào mở được app tương ứng (Dev Tools chỉ cho mở hai app này, xem `now://app`). */
const APP_OF = { Claude: 'claude', Antigravity: 'antigravity' };
const GO_ICON = html`<svg viewBox="0 0 24 24" width="11" height="11" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M7 17L17 7"/><path d="M8 7h9v9"/></svg>`;

/** Lời nhắc của Claude, cộng một nút làm luôn việc nó bảo: token Claude Code hết hạn hay
 * chưa đăng nhập thì mở Terminal chạy sẵn `claude` (Dev Tools chặn `now://claude-login`,
 * chỉ chạy đúng lệnh đó). */
function claudeNote(q) {
  const note = quotaNote(q);
  if (!note || !['token-expired', 'no-auth'].includes(q?.degraded)) return note;
  return html`${note}${loginBtn()}`;
}
const loginBtn = () => html`<button type="button" class="dt-termbtn" data-claude-login title="${t('dt.claudeLoginTitle')}">
    <svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 17l6-5-6-5"/><path d="M12 19h8"/></svg>${t('dt.claudeLogin')}</button>`;

/** Số của nguồn này là ảnh chụp cũ (vd. Antigravity đang tắt nên không hỏi được): nói rõ
 * số từ bao giờ và cách làm mới, không thì phần trăm cũ trông y như số của bây giờ. */
function staleNote(src, name) {
  if (!src?.stale || src.at == null) return '';
  // Chỉ mời mở app khi app đang đóng thật. App mở rồi mà vẫn không đọc được (vd. Antigravity
  // 2.39 khoá cổng) thì nói thẳng lý do, đừng hứa một cú bấm không làm được gì.
  const app = src.degraded === 'not-running' ? APP_OF[name] : null;
  const why = src.degraded === 'locked' ? html` · ${t('dt.qLocked', { name })}` : '';
  return html`<div class="dt-stale" role="note"><svg viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/></svg>${t('dt.qStale', { ago: ago(Date.now() - src.at) })}${why}${app ? html` · <button type="button" class="dt-stale-go" data-app="${app}">${t('dt.qStaleOpen', { name })}</button>` : ''}</div>`;
}

/** Gói và tài khoản của một công cụ, in nhỏ cạnh tên nhóm: "Max 20x · ai@x.com". */
const PLAN_OF = { Claude: 'claude', Cursor: 'cursor', Antigravity: 'antigravity' };
function planTag(name, plans) {
  const p = plans?.[PLAN_OF[name]];
  if (!p?.ok) return '';
  const label = p.label ?? (Number.isFinite(p.cents) ? t('dt.planCents', { usd: p.cents / 100 }) : null);
  const email = p.account?.email ?? null;
  if (!label && !email) return '';
  const tip = [
    label && (p.derived ? t('dt.planDerived', { label }) : t('dt.planTip', { label })),
    email && t('dt.planAccount', { email }),
    p.account?.org && t('dt.planOrg', { org: p.account.org }),
  ].filter(Boolean).join('\n');
  return html`<span class="dt-plan" title="${tip}">${label ? html`<b>${label}</b>` : ''}${label && email ? html`<span class="dt-plan-sep" aria-hidden="true">·</span>` : ''}${email ? html`<span class="dt-plan-mail">${email}</span>` : ''}</span>`;
}

function quotaGroup(name, rows, o, src, note = '') {
  const app = APP_OF[name];
  const head = app
    ? html`<button type="button" class="mb-agent-n dt-appname" data-app="${app}" title="${t('dt.appOpen', { name })}">${name}<span class="dt-appname-go">${GO_ICON}</span></button>`
    : html`<span class="mb-agent-n">${name}</span>`;
  return html`<div class="mb-agent">
    <div class="mb-agent-h">${head}${planTag(name, o.plans)}<span class="rule"></span></div>
    ${staleNote(src, name)}
    ${rows.length ? rows.map((r) => quotaWin(r, o)) : html`<div class="mb-none mb-none-sm">${t('mb.noSource', { name })}</div>`}
    ${note}
  </div>`;
}

/* ── One row per AI ─────────────────────────────────────────────────────────────────────
 * What is left and when it refreshes, or why there is no number. The words come from the server
 * (src/collect/aiquota.js), so this page and Dev Buddy's Overview say the same thing.
 * The mark is a neutral stand-in: a maker's own mark goes in its place once its use is settled. */
/** The bar holds what is left, cut into the window's days or hours; the line is how much of its time is left.
 * Colour that stops short of the line: spent faster than the time goes by. */
const aiBar = (w, lead) => html`<span class="aq-bar${lead ? ' lead' : ''}" data-lv="${w.level}" title="${w.time == null ? '' : t('aq.time', { p: w.time })}" aria-hidden="true">
  ${Array.from({ length: w.parts || 1 }, (_, i) => html`<i><b style="width:${Math.max(0, Math.min(1, (w.left / 100) * (w.parts || 1) - i)) * 100}%"></b></i>`)}
  ${w.time == null ? '' : html`<u style="left:${w.time}%"></u>`}</span>`;
const aiWin = (w, lead) => html`<div class="aq-w">${aiBar(w, lead)}<span class="aq-say"><span>${w.name}${lead ? '' : html` ${t('aq.left')} <b data-lv="${w.level}">${w.left}%</b>`}${w.again ? `, ${w.again}` : ''}</span>${w.out ? html`<span class="aq-out" data-lv="${w.level}">${w.out}</span>` : ''}</span></div>`;

function aiRow(r, login) {
  const [lead, ...rest] = r.windows;
  const note = [r.old, r.why].filter(Boolean).join('. ');
  return html`<li class="aq-row" data-ai="${r.id}">
    <span class="aq-mark" aria-hidden="true">${r.name.slice(0, 1)}</span>
    <div class="aq-b">
      <span class="aq-name">${r.name}${r.reading && lead ? html`<i class="aq-spin" role="img" aria-label="${t('aq.reading')}"></i>` : ''}</span>
      ${r.state === 'loading' ? html`<span class="aq-say"><i class="aq-spin" aria-hidden="true"></i>${t('aq.reading')}</span>` : note ? html`<span class="aq-say">${note}</span>` : ''}
      ${login && r.id === 'claude' ? login : ''}
    </div>
    ${lead ? html`<span class="aq-n" data-lv="${lead.level}" title="${t('dt.qBarUsed')} ${lead.used}%"><small>${t('aq.left')}</small>${lead.level === 'ok' ? '' : html`<i aria-hidden="true">!</i>`}${lead.left}%</span>` : ''}
    ${lead ? html`<div class="aq-ws">${aiWin(lead, true)}${rest.map((w) => aiWin(w, false))}</div>` : ''}
  </li>`;
}

export function aiRows(rows, login = '') {
  const list = rows ?? ['Claude', 'Gemini', 'Codex'].map((name) => ({ id: name.toLowerCase(), name, state: 'loading', windows: [], reading: true }));
  return html`<ul class="aq">${list.map((r) => aiRow(r, login))}</ul>`;
}

/* ── Trang Phiên (mục "Phiên" trong nhóm AI của Dev Tools) ───────────────────────────────
 * Màn Phiên của dashboard, vẽ lại cho khung popover và mở ngay tại chỗ thay vì một link ↗
 * ra cửa sổ dashboard. Câu nó trả lời: phiên nào đang chờ mình, phiên nào đang chạy và
 * đang làm tới đâu. */

/** Phiên nào cần mình trước: chờ bạn → đang chạy → ngủ (gần nhất trước). */
const SESS_RANK = (x) => (x.sleeping ? 2 : x.status === 'idle' ? 0 : 1);
/** Mỗi dự án hiện tối đa ngần này phiên ngủ; phiên thức thì luôn hiện hết. */
const SLEEP_KEEP = 3;

function sessionRow(x) {
  const state = x.sleeping ? 'sleep' : x.status === 'idle' ? 'wait' : 'busy';
  const when = state === 'sleep' ? t('dt.sSleep', { ago: ago(x.idleMs) })
    : state === 'wait' ? ((x.humanIdleMs ?? x.idleMs) < 60_000 ? t('dt.sWaitNow') : t('dt.sWait', { ago: ago(x.humanIdleMs ?? x.idleMs) }))
      : t('dt.sBusy');
  const title = x.title ?? x.name ?? x.short;
  const td = x.todos;
  const pct = td?.total ? Math.round((td.done / td.total) * 100) : 0;
  const doing = td?.active?.activeForm || td?.active?.subject || td?.next?.subject || '';
  // Cả hàng là nút: bấm đâu cũng mở lại phiên (hoặc chép lệnh resume khi app Claude không mở
  // được nó). Chữ "Mở" chỉ hiện ra khi rê, như lời hứa của cú bấm, không chiếm chỗ thường trực.
  const door = x.ccdId
    ? { attr: 'data-go', val: claudeSession(x.ccdId), tip: t('dt.sOpenTitle', { title }), hint: t('dt.sOpen') }
    : x.resumeCmd ? { attr: 'data-copy', val: x.resumeCmd, tip: t('dt.sCopyTitle'), hint: t('dt.sCopy') } : null;
  const inner = html`<span class="dt-sdot" aria-hidden="true"></span>
    <span class="dt-sbody">
      <span class="dt-stitle">${title}</span>
      <span class="dt-smeta"><span class="dt-swhen">${when}</span> · ${x.short}${x.startedAt ? html` · ${t('sessions.opened', { time: clock(x.startedAt) })}` : ''}</span>
    </span>
    <span class="dt-stodo">${td?.total
      ? html`<span class="dt-stodo-h"><span>${t('sessions.tasks', { done: td.done, total: td.total })}</span><b>${pct}%</b></span>
        <span class="dt-strack"><i style="--p:${pct}%"></i></span>
        ${doing ? html`<span class="dt-sdoing">${doing}</span>` : ''}`
      : ''}</span>
    ${door ? html`<span class="dt-shint" aria-hidden="true">${door.hint}<svg viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M9 6l6 6-6 6"/></svg></span>` : ''}`;
  return html`<li class="dt-sess ${state}">${door
    ? door.attr === 'data-go'
      ? html`<button type="button" class="dt-srow" data-go="${door.val}" title="${door.tip}">${inner}</button>`
      : html`<button type="button" class="dt-srow" data-copy="${door.val}" title="${door.tip}">${inner}</button>`
    : html`<div class="dt-srow">${inner}</div>`}</li>`;
}

/** Hai nút mở thẳng app: Claude (nơi các phiên này sống) và Antigravity. Dev Tools chặn
 * `now://app?name=…` và chỉ mở đúng hai app này. */
function appDoors(s) {
  const surf = (k) => (s?.surfaces ?? []).find((f) => f.key === k) ?? {};
  const c = surf('claude-desktop');
  const ag = surf('antigravity');
  const door = (name, icon, label, on, sub) => html`<button type="button" class="dt-app ${on ? 'on' : ''}" data-app="${name}" title="${t('dt.appOpen', { name: label })}">
    <span class="dt-app-ic" aria-hidden="true">${icon}</span>
    <span class="dt-app-b"><span class="dt-app-n">${label}<span class="dt-app-dot" aria-hidden="true"></span></span><span class="dt-app-s">${sub}</span></span>
    <svg class="dt-app-go" viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M7 17L17 7"/><path d="M8 7h9v9"/></svg>
  </button>`;
  return html`<div class="dt-apps">
    ${door('claude', surfaceIcon('claude-desktop'), 'Claude', c.running,
      c.running ? t('dt.appClaudeOn', { awake: c.awake ?? 0, total: c.sessions ?? 0 }) : t('dt.appOff'))}
    ${door('antigravity', surfaceIcon('antigravity'), 'Antigravity', ag.running,
      ag.running ? t('dt.appAgOn', { n: ag.sessions ?? 0 }) : t('dt.appOff'))}
  </div>`;
}

/** Nút gạt "báo khi phiên chờ bạn". Trạng thái do Dev Tools giữ (thông báo phải chạy cả khi
 * popover đóng): trang nhận nó qua `?notify=1`, gạt thì gửi `now://notify?on=…`. */
function notifySwitch(on, ring) {
  return html`<div class="dt-notify ${on ? 'on' : ''} ${ring ? 'ring' : ''}">
    <svg class="dt-notify-ic" viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M6 8a6 6 0 1 1 12 0c0 7 3 9 3 9H3s3-2 3-9"/><path d="M10.3 21a1.94 1.94 0 0 0 3.4 0"/></svg>
    <span class="dt-notify-b"><span id="dt-notify-l">${t('dt.notifyLabel')}</span><span class="dt-notify-s">${t('dt.notifySub')}</span></span>
    <button type="button" class="dt-switch" role="switch" aria-checked="${on ? 'true' : 'false'}" aria-labelledby="dt-notify-l" data-notify><span class="dt-switch-k"></span></button>
  </div>`;
}

function sessionsPage(s, opts = {}) {
  const groups = [
    ...(s?.projects ?? []).map((p) => ({ name: p.name, list: p.sessions ?? [] })),
    { name: t('sessions.unassigned'), list: s?.unassignedSessions ?? [] },
  ]
    .map((g) => ({ ...g, list: [...g.list].sort((a, b) => SESS_RANK(a) - SESS_RANK(b) || (b.lastActivityAt ?? 0) - (a.lastActivityAt ?? 0)) }))
    .filter((g) => g.list.length)
    .sort((a, b) => b.list.filter((x) => !x.sleeping).length - a.list.filter((x) => !x.sleeping).length);
  const st = s?.stats ?? {};
  const wait = groups.flatMap((g) => g.list).filter((x) => !x.sleeping && x.status === 'idle').length;
  return html`<div class="dt dt-page">
    <header class="dt-top">
      <h1 class="dt-title"><span class="dt-mark" aria-hidden="true">◈</span>${t('dt.sessions')}</h1>
      <span class="dt-meta">${t('dt.sSummary', { awake: st.awake ?? 0, total: st.sessions ?? 0, wait })} · ${t('mb.scan', { ago: ago(Date.now() - (s?.generatedAt ?? Date.now())) })}</span>
    </header>
    ${appDoors(s)}
    ${notifySwitch(!!opts.notify, !!opts.ring)}
    <section class="dt-card dt-fill dt-sesspage">
      ${groups.length
        ? groups.map((g) => {
            const awake = g.list.filter((x) => !x.sleeping);
            const asleep = g.list.filter((x) => x.sleeping);
            const rest = Math.max(0, asleep.length - SLEEP_KEEP);
            return html`<div class="dt-sgroup">
              <h2 class="dt-sgroup-h"><span>${g.name}</span><span class="dt-count">${awake.length}/${g.list.length}</span></h2>
              <ul class="dt-slist">${[...awake, ...asleep.slice(0, SLEEP_KEEP)].map(sessionRow)}</ul>
              ${rest ? html`<p class="dt-smore">${t('dt.sMore', { n: rest })}</p>` : ''}
            </div>`;
          })
        : html`<p class="dt-none">${t('dt.sNone')}</p>`}
    </section>
  </div>`;
}

export function devtoolsView(s, opts = {}) {
  if (opts.view === 'sessions') return sessionsPage(s, opts);
  const o = { tall: true, inline: false, est: 'mid', plans: s?.plans, ...opts };
  const ui = o.ui ?? {};
  const b = briefing(s, { greet: false });
  const st = s?.stats ?? {};
  const phase = phaseOf(new Date().getHours());
  const claude = stripRows(b.quota.rows);
  const ext = toolWindows(s);
  const cursor = ext.filter((r) => r.key === 'cursor');
  const ag = ext.filter((r) => r.key.startsWith('ag-'));

  const mainKey = ui.main === 'task' ? 'task' : 'quota';
  const detail = !!ui.detail;
  const login = ['token-expired', 'no-auth', 'login-expired'].includes(s?.quota?.degraded) ? loginBtn() : '';
  const quotaCard = (swap) => card(
    t('dt.quota'),
    detail
      ? html`<div class="mb-wrap dt-flat dt-quota">
      ${quotaGroup('Claude', claude, o, null, claudeNote(s?.quota))}
      ${cursor.length ? quotaGroup('Cursor', cursor, o, s?.cursor) : ''}
      ${ag.length ? quotaGroup('Antigravity', ag, o, s?.agQuota) : ''}
    </div>`
      : aiRows(ui.quotas, login),
    {
      cls: 'dt-fill dt-limits',
      tools: html`<span class="dt-tools"><button type="button" class="aq-more" data-detail aria-expanded="${detail ? 'true' : 'false'}">${t(detail ? 'aq.less' : 'aq.more')}</button>${swap ? swapBtn('quota') : ''}</span>`,
    },
  );
  const leads = allLeads(b, s);
  const cardOf = (k, swap) => (k === 'task' ? taskCard(leads, ui, swap) : quotaCard(swap));
  const main = cardOf(mainKey, false);
  const side = cardOf(MAIN_OF[mainKey], true);

  return html`<div class="dt">
    <header class="dt-top">
      <h1 class="dt-title"><span class="dt-mark" aria-hidden="true">◈</span>NOW</h1>
      <span class="dt-meta">
        ${st.awake ? html`${t('mb.awake', { n: st.awake })} · ` : ''}${t('mb.scan', { ago: ago(Date.now() - (s?.generatedAt ?? Date.now())) })}
      </span>
    </header>

    <div class="dt-grid">
      <div class="dt-col" style="--mb-w:${SIDE_W}px">
        ${budHero(s, phase) || html`<section class="dt-card dt-hero mb-wrap sky-${phase}" style="${lifeClock()}">
          ${scene(b, phase, o.pet, o.bump, false)}
          ${saying(b)}
        </section>`}
        ${side}
      </div>

      <div class="dt-col">
        ${main}
      </div>
    </div>
  </div>`;
}

