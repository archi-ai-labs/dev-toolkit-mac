// Tab NOW của popover Dev Tools. Cùng khung với menubar.js (nạp state, nạp sổ quản gia,
// bấm nút nghỉ), chỉ khác hàm vẽ: devtoolsView bày cho khung 824×600.
import { mount, setVars } from './lib/dom.js';
import { devtoolsView, claudeNew } from './lib/devtools-view.js';
import { getLang, t } from './lib/i18n.js';
import { errorView } from './lib/menubar-view.js';
import { loadPet as cachedPet } from './lib/petcache.js';
import { coinGain, fetchPet, startBreak } from './lib/petledger.js';
import { livePet } from './lib/petmath.js';

const root = document.getElementById('dt');
/** Màn nào của NOW: Dev Tools mở `popover.html` cho Tổng quan, `?view=sessions` cho mục Phiên. */
const VIEW = new URLSearchParams(location.search).get('view') ?? 'overview';
// Công tắc "báo khi phiên chờ bạn": Dev Tools giữ trạng thái thật, trang chỉ phản chiếu nó.
let NOTIFY = new URLSearchParams(location.search).get('notify') === '1';
// Chuông lắc một lần ngay lúc gạt bật. Hạ cờ sau khi lắc xong để lượt vẽ lại 30 s sau không lắc nữa.
let RING = false;
/** `?header=0`: Dev Tools vẽ đầu trang của riêng nó phía trên khung này, nên trang bỏ dòng tiêu đề .dt-top của mình. */
if (new URLSearchParams(location.search).get('header') === '0') document.documentElement.classList.add('dt-noheader');
const REFRESH_MS = 30_000;

let state = null;
let pet = cachedPet();
let bump = 0;
let painted = false;
let doneTimer = null;
let flashTimer = null;

/**
 * Trạng thái của thẻ việc, giữ qua các lượt vẽ lại:
 * - `idx`: việc đang bày (nút "›" tăng nó);
 * - `draft`: câu trả lời đang gõ, để lượt làm mới 30 giây không xoá mất;
 * - `done`: việc vừa bấm làm. Server chỉ biết việc xong ở lượt quét sau (30–60 giây), nên
 *   ẩn nó tại chỗ để không ai bấm lần hai và chạy hai lần.
 */
const DONE_KEY = 'now.dt.done';
const DONE_MS = 15 * 60_000;

/** Popover đóng là trang bị tháo (about:blank), nên `done` phải sống qua lần mở sau. */
function loadDone() {
  try {
    const saved = JSON.parse(localStorage.getItem(DONE_KEY) ?? '{}');
    return new Map(Object.entries(saved).filter(([, at]) => Date.now() - at < DONE_MS));
  } catch {
    return new Map();
  }
}

/** Thẻ nào đang ở khung lớn bên phải: 'quota' (mặc định) hay 'task'. Nhớ qua các lần mở. */
const MAIN_KEY = 'now.dt.main';
function loadMain() {
  try {
    return localStorage.getItem(MAIN_KEY) === 'task' ? 'task' : 'quota';
  } catch {
    return 'quota';
  }
}

/** The quota card shows a row per AI; "Details" brings back pace, waste and the per-model windows. Remembered. */
const DETAIL_KEY = 'now.dt.quotaDetail';
function loadDetail() {
  try {
    return localStorage.getItem(DETAIL_KEY) === '1';
  } catch {
    return false;
  }
}

const ui = { idx: 0, draft: '', done: loadDone(), flash: null, main: loadMain(), detail: loadDetail(), quotas: null };

/** Thẻ còn nội dung bên dưới chỗ đang thấy thì mép dưới mờ dần (.more trong popover.css). */
function markMore(card) {
  for (const c of card ? [card] : root.querySelectorAll('.dt-fill')) {
    c.classList.toggle('more', c.scrollHeight - c.scrollTop > c.clientHeight + 2);
  }
}

root.addEventListener('scroll', (e) => {
  if (e.target.classList?.contains('dt-fill')) markMore(e.target);
}, true);

const reduceMotion = matchMedia('(prefers-reduced-motion: reduce)');
const EASE = 'cubic-bezier(.2,0,0,1)';
const ENTER = 'cubic-bezier(.05,.7,.1,1)';
const cardKey = (c) => (c.classList.contains('dt-limits') ? 'quota' : 'task');

/**
 * Bấm ⤢: hai thẻ bay chéo đổi chỗ. Chụp khung của từng thẻ trước khi vẽ lại, vẽ lại, rồi cho
 * một bản sao bay từ khung cũ sang khung mới và mờ đi trong lúc thẻ thật hiện dần ở chỗ mới.
 * Không có chuyển động thì người ta không thấy thẻ nào đi đâu, chỉ thấy cả trang nháy.
 */
function swapCards(to) {
  if (reduceMotion.matches) {
    ui.main = to;
    return render();
  }
  const old = new Map();
  for (const c of root.querySelectorAll('.dt-col > .dt-fill')) {
    const r = c.getBoundingClientRect();
    const g = c.cloneNode(true);
    g.classList.add('dt-ghost');
    old.set(cardKey(c), { r, g });
  }
  ui.main = to;
  render();
  for (const c of root.querySelectorAll('.dt-col > .dt-fill')) {
    const o = old.get(cardKey(c));
    if (!o) continue;
    const n = c.getBoundingClientRect();
    const dx = n.left - o.r.left;
    const dy = n.top - o.r.top;
    root.append(o.g);
    setVars(o.g, { '--gx': `${o.r.left}px`, '--gy': `${o.r.top}px`, '--gw': `${o.r.width}px`, '--gh': `${o.r.height}px` });
    o.g.animate(
      [
        { transform: 'none', opacity: 1 },
        { transform: `translate(${dx}px, ${dy}px) scale(${n.width / o.r.width}, ${n.height / o.r.height})`, opacity: 0 },
      ],
      { duration: 320, easing: EASE },
    ).finished.then(() => o.g.remove(), () => o.g.remove());
    c.animate(
      [{ opacity: 0, transform: `translate(${-dx * 0.25}px, ${-dy * 0.25}px)` }, { opacity: 1, transform: 'none' }],
      { duration: 320, delay: 60, easing: ENTER, fill: 'backwards' },
    );
  }
}

function render() {
  const live = livePet(pet);
  const focused = document.activeElement?.classList.contains('dt-in');
  mount(root, devtoolsView(state, { notify: NOTIFY, ring: RING, pet: live, bump, ui, view: VIEW }));
  if (focused) {
    const inp = root.querySelector('.dt-in');
    inp?.focus();
    inp?.setSelectionRange(inp.value.length, inp.value.length);
  }
  markMore();
  refreshCard();
  bump = 0;
  painted = true;
  clearTimeout(doneTimer);
  if (live?.doing) doneTimer = setTimeout(render, live.doing.leftMs + 80);
}

async function loadPet() {
  const fresh = await fetchPet();
  if (!fresh) return;
  if (painted && pet) bump = coinGain(pet, fresh) || bump;
  pet = fresh;
  if (state) render();
}

async function startMove(kind) {
  const fresh = await startBreak(kind);
  if (!fresh) return;
  pet = fresh;
  render();
}

/**
 * Cửa ra ngoài trang: Dev Tools chặn mọi điều hướng của khung này. `claude://` mở app
 * Claude, `now://copy` chép vào clipboard — trang chạy trên localhost nên không tự với tới
 * clipboard hay app khác được.
 */
const leave = (url) => { location.href = url; };

function flash(lead, text) {
  ui.flash = { lead, text };
  clearTimeout(flashTimer);
  flashTimer = setTimeout(() => { ui.flash = null; if (state) render(); }, 4000);
}

/** Đã mở Claude cho việc này: ẩn nó, sang việc kế. */
function handled(lead) {
  if (!lead) return;
  ui.done.set(lead, Date.now());
  ui.draft = '';
  try {
    localStorage.setItem(DONE_KEY, JSON.stringify(Object.fromEntries(ui.done)));
  } catch {
    /* không lưu được thì chỉ ẩn trong lần mở này */
  }
}

root.addEventListener('click', (e) => {
  const mv = e.target.closest('[data-mb-move]');
  if (mv && state) return startMove(mv.dataset.mbMove);

  const sw = e.target.closest('[data-main]');
  if (sw) {
    try {
      localStorage.setItem(MAIN_KEY, sw.dataset.main);
    } catch {
      /* không lưu được thì chỉ giữ trong lần mở này */
    }
    return swapCards(sw.dataset.main);
  }

  if (e.target.closest('[data-detail]')) {
    ui.detail = !ui.detail;
    try {
      localStorage.setItem(DETAIL_KEY, ui.detail ? '1' : '0');
    } catch {
      /* không lưu được thì chỉ giữ trong lần mở này */
    }
    render();
    return root.querySelector('[data-detail]')?.focus();
  }

  const step = e.target.closest('[data-step]');
  if (step) {
    ui.idx += Number(step.dataset.step);
    ui.draft = '';
    return render();
  }

  if (e.target.closest('[data-notify]')) {
    NOTIFY = !NOTIFY;
    RING = NOTIFY;
    if (RING) setTimeout(() => { RING = false; }, 900);
    leave(`now://notify?on=${NOTIFY ? 1 : 0}`);
    return render();
  }
  if (e.target.closest('[data-claude-login]')) return leave('now://claude-login');

  const app = e.target.closest('[data-app]');
  if (app) return leave(`now://app?${new URLSearchParams({ name: app.dataset.app })}`);

  const go = e.target.closest('[data-go]');
  if (go) {
    handled(go.dataset.lead);
    leave(go.dataset.go);
    return render();
  }

  const cp = e.target.closest('[data-copy]');
  if (cp) {
    leave(`now://copy?${new URLSearchParams({ text: cp.dataset.copy })}`);
    flash(cp.dataset.lead, t('dt.copied'));
    return render();
  }
});

root.addEventListener('input', (e) => {
  if (!e.target.classList.contains('dt-in')) return;
  ui.draft = e.target.value;
  const btn = e.target.form?.querySelector('[type=submit]');
  if (btn) btn.disabled = !ui.draft.trim();
});

// Enter chốt, Shift+Enter xuống dòng. Đang gõ dấu (IME) thì Enter là của bộ gõ, không phải của form.
root.addEventListener('keydown', (e) => {
  if (e.key !== 'Enter' || e.shiftKey || e.isComposing || e.keyCode === 229 || !e.target.classList.contains('dt-in')) return;
  e.preventDefault();
  e.target.form?.requestSubmit();
});

root.addEventListener('submit', (e) => {
  const f = e.target.closest('[data-decide]');
  if (!f) return;
  e.preventDefault();
  const answer = ui.draft.replace(/\s+/g, ' ').trim();
  if (!answer) return;
  handled(f.dataset.lead);
  leave(claudeNew(f.dataset.cwd || null, `chốt ${f.dataset.decide}: ${answer}`));
  render();
});

async function load() {
  let res;
  try {
    res = await fetch('/api/state');
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    state = await res.json();
    render();
  } catch (err) {
    if (!state) mount(root, errorView(err.message, 360));
    return;
  }
  // Bản trong cache đã cũ thì server đang dựng bản mới phía sau: hỏi lại để lấy ngay khi xong.
  if (res.headers.get('x-now-building') !== '1') return;
  try {
    const fresh = await fetch('/api/state?wait=1');
    if (!fresh.ok) return;
    state = await fresh.json();
    render();
  } catch {
    /* bản cũ vẫn đang trên màn hình */
  }
}

/** A row per AI, from its own question: a tool takes seconds to answer and must not hold up the rest of the page. */
let quotaTimer = 0;
async function loadQuotas() {
  clearTimeout(quotaTimer);
  try {
    const res = await fetch(`/api/quotas?lang=${getLang()}`);
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    ui.quotas = (await res.json()).rows;
    if (state) render();
    if (ui.quotas.some((r) => r.reading)) quotaTimer = setTimeout(loadQuotas, 1500);
  } catch {
    /* the server is away: `load` says so, and the next round asks again */
  }
}

load();
loadPet();
if (VIEW === 'overview') loadQuotas();
setInterval(() => {
  if (document.hidden) return;
  load();
  if (VIEW === 'overview') loadQuotas();
}, REFRESH_MS);

/* ── Thẻ hover của hạn mức ─────────────────────────────────────────────────────────────
   Theo hiệu ứng tooltip-delay của dm-web: chuột phải DỪNG 500ms mới mở (lướt qua thì
   không), đã mở rồi thì rê sang hàng kế hiện ngay (ấm thêm 300ms sau khi đóng). Focus
   bằng phím mở ngay, Esc đóng. Thẻ nằm ở <body>, nội dung chép từ khối ẩn trong hàng. */
const OPEN_DELAY_MS = 500;
const WARM_MS = 300;
const qcard = document.createElement('div');
qcard.className = 'dq-card';
qcard.id = 'dq-card';
qcard.setAttribute('role', 'tooltip');
document.body.append(qcard);
let cardFor = null;
let cardTimer = 0;
let warmUntil = 0;

/** Dưới hàng, không vừa thì trên, không vừa nữa thì bên trái/phải: thẻ không được che chính hàng đang đọc. */
function placeCard(row) {
  const r = row.getBoundingClientRect();
  const c = qcard.getBoundingClientRect();
  const G = 6;
  const M = 8;
  const clampY = (y) => Math.max(M, Math.min(innerHeight - c.height - M, y));
  const clampX = (x) => Math.max(M, Math.min(innerWidth - c.width - M, x));
  let x;
  let y;
  if (r.bottom + G + c.height <= innerHeight - M) [x, y] = [clampX(r.left), r.bottom + G];
  else if (r.top - G - c.height >= M) [x, y] = [clampX(r.left), r.top - G - c.height];
  else if (r.left - G - c.width >= M) [x, y] = [r.left - G - c.width, clampY(r.top)];
  else [x, y] = [clampX(r.right + G), clampY(r.top)];
  setVars(qcard, { '--qx': `${Math.round(x)}px`, '--qy': `${Math.round(y)}px` });
}

function showCard(row) {
  clearTimeout(cardTimer);
  const src = row.querySelector('.dq-card-src');
  if (!src) return;
  qcard.replaceChildren(...src.cloneNode(true).childNodes);
  cardFor?.removeAttribute('aria-describedby');
  cardFor = row;
  row.setAttribute('aria-describedby', 'dq-card');
  qcard.classList.add('on');
  placeCard(row);
}

function hideCard() {
  clearTimeout(cardTimer);
  if (!cardFor) return;
  cardFor.removeAttribute('aria-describedby');
  cardFor = null;
  warmUntil = Date.now() + WARM_MS;
  qcard.classList.remove('on');
}

/** Lượt vẽ lại 30 giây thay cả DOM: thẻ đang mở thì bám vào hàng mới cùng cửa sổ, số mới. */
function refreshCard() {
  if (!cardFor) return;
  const row = root.querySelector(`.dq-win[data-qk="${CSS.escape(cardFor.dataset.qk)}"]`);
  if (row) showCard(row);
  else hideCard();
}

root.addEventListener('pointerover', (e) => {
  const row = e.target.closest('.dq-win');
  if (row === cardFor) return;
  if (!row) return hideCard();
  clearTimeout(cardTimer);
  if (cardFor || Date.now() < warmUntil) showCard(row);
  else cardTimer = setTimeout(() => showCard(row), OPEN_DELAY_MS);
});
root.addEventListener('pointerleave', hideCard);
root.addEventListener('focusin', (e) => {
  const row = e.target.closest('.dq-win');
  if (row) showCard(row);
  else hideCard();
});
root.addEventListener('scroll', hideCard, true);
document.addEventListener('keydown', (e) => {
  if (e.key === 'Escape' && cardFor) hideCard();
});
