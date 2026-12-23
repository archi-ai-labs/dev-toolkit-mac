// Sample content and the parts all three sketches share. Titles are made up. Nothing here is fetched.
const P = {
  spark: '<path d="M8 2l1.4 4.600L14 8l-4.600 1.400L8 14l-1.400-4.600L2 8l4.600-1.400z"/>', chat: '<path d="M2.500 3.500h8v6h-4l-2.500 2v-2H2.500zM12 6.500h1.500v5H12v1.700l-2-1.700H7.500"/>', x: '<path d="M4 4l8 8M12 4l-8 8"/>', out: '<path d="M5 11l6-6M6 5h5v5"/>',
  plus: '<path d="M8 3v10M3 8h10"/>', word: '<circle cx="7" cy="7" r="4"/><path d="M10 10l3.500 3.500"/>', repo: '<path d="M8 2l5.500 3v6L8 14l-5.500-3V5zM2.500 5L8 8l5.500-3M8 8v6"/>', feed: '<path d="M3 13a0 0 0 0 0 0 0M3 8.500A4.500 4.500 0 0 1 7.500 13M3 4a9 9 0 0 1 9 9"/>',
  news: '<path d="M2.500 3.500h9v9h-8a1 1 0 0 1-1-1zM11.500 6h2v5.500a1 1 0 0 1-2 0M5 6h4M5 8.500h4"/>', down: '<path d="M4 6l4 4 4-4"/>', up: '<path d="M8 13V3M4 7l4-4 4 4"/>', re: '<path d="M13 8a5 5 0 1 1-1.500-3.600M13 2.500v3h-3"/>', off: '<path d="M2 6a9 9 0 0 1 12 0M4.500 9a5 5 0 0 1 7 0M8 12h0M3 14L13 2"/>', sky: '<path d="M4.500 12.500h7a2.500 2.500 0 0 0 0-5 4 4 0 0 0-7.700 1A2 2 0 0 0 4.500 12.500z"/>',
  pin: '<path d="M8 14s4.500-4 4.500-7.500a4.500 4.500 0 0 0-9 0C3.500 10 8 14 8 14z"/><circle cx="8" cy="6.500" r="1.500"/>', stop: '<circle cx="8" cy="8" r="5.500"/><path d="M5.500 8h5"/>', mic: '<rect x="6" y="2" width="4" height="7" rx="2"/><path d="M3.500 7.500a4.500 4.500 0 0 0 9 0M8 12v2"/>', check: '<path d="M3 8.500l3.500 3.500L13 4.500"/>', right: '<path d="M6 4l4 4-4 4"/>', me: '<circle cx="8" cy="5.500" r="2.500"/><path d="M3 13.500a5 5 0 0 1 10 0"/>',
};
const ic = k => `<svg class="i" viewBox="0 0 16 16" aria-hidden="true">${P[k]}</svg>`;
// Weather drawn in two tones: a sun or moon behind, a lit cloud in front, drops that lean with the wind.
function wx(kind, s) {
  const id = 'g' + (wx.n = (wx.n || 0) + 1), big = s >= 56;
  const sun = (x, y, r) => `<g stroke="var(--sun)" stroke-width="2.200" stroke-linecap="round">${[...Array(8)].map((_, i) => { const a = i * Math.PI / 4, c = Math.cos(a), d = Math.sin(a); return `<path d="M${(x + c * (r + 3.600)).toFixed(1)} ${(y + d * (r + 3.600)).toFixed(1)}L${(x + c * (r + 6.600)).toFixed(1)} ${(y + d * (r + 6.600)).toFixed(1)}"/>` }).join('')}</g><circle cx="${x}" cy="${y}" r="${r}" fill="url(#${id}s)"/>`;
  const cloud = y => `<path transform="translate(0 ${y})" d="M14 38a8.500 8.500 0 0 1-.8-16.960A11.500 11.500 0 0 1 35 18.500 9.800 9.800 0 0 1 36 38z" fill="url(#${id}c)"/>` + (big ? `<path transform="translate(0 ${y})" d="M16.500 22.500a8.500 8.500 0 0 1 7-6.500" fill="none" stroke="#fff" stroke-opacity=".55" stroke-width="1.600" stroke-linecap="round"/>` : '');
  const drops = [[15, 35], [23, 37], [31, 35]].map(([x, y]) => `<path d="M${x} ${y}l-2.400 6.500" stroke="var(--rain)" stroke-width="2.600" stroke-linecap="round"/>`).join('');
  const b = { sun: sun(24, 24, 9.5), part: sun(32, 16, 7.5) + cloud(3), cloud: cloud(-2), rain: cloud(-6) + drops, moon: `<path d="M28 9a15.500 15.500 0 1 0 11.500 22A13 13 0 0 1 28 9z" fill="var(--moon)"/>` }[kind];
  return `<svg class="wx" width="${s}" height="${s}" viewBox="0 0 48 48" aria-hidden="true"><defs><linearGradient id="${id}s" x2="1" y2="1"><stop stop-color="var(--sun2)"/><stop offset="1" stop-color="var(--sun)"/></linearGradient><linearGradient id="${id}c" x2="0" y2="1"><stop stop-color="var(--cl)"/><stop offset="1" stop-color="var(--cl2)"/></linearGradient></defs>${b}</svg>`;
}
const W = { city: 'TP.HCM', temp: 31, kind: 'part', words: 'Ít mây', high: 33, low: 24, rain: 80, say: 'Dễ mưa từ 17 giờ, nhớ mang ô.',
  hours: [[14, 32, 10, 'part'], [15, 32, 20, 'part'], [16, 31, 35, 'cloud'], [17, 28, 75, 'rain'], [18, 27, 80, 'rain'], [19, 26, 55, 'rain'], [20, 26, 25, 'cloud'], [21, 25, 10, 'moon']],
  days: [['Thứ Năm', 'Mai', 'rain', 32, 24, 65], ['Thứ Sáu', 'Th 6', 'part', 31, 23, 15]] };
const N = [['Metro số 1 tăng chuyến dịp cuối năm, chạy tới 23 giờ để phục vụ người đi xem pháo hoa', 'VnExpress', 8], ['Miền Trung đón đợt lạnh mới từ đêm Giáng sinh', 'Tuổi Trẻ', 19], ['Vé tàu Tết còn chỗ ở nhiều chuyến ban ngày', 'Google News', 26], ['Trường học được chủ động lịch nghỉ Tết dương lịch, phụ huynh cần xem thông báo riêng', 'VnExpress', 41], ['Cà phê xuất khẩu lập kỷ lục mới về giá trị', 'Tuổi Trẻ', 55], ['Đường ven biển nối ba tỉnh thông xe kỹ thuật', 'Google News', 72], ['Thư viện thành phố mở cửa cả buổi tối', 'Tuổi Trẻ', 95], ['Giá thuê nhà quanh khu công nghệ cao đi ngang', 'VnExpress', 130]].map(([t, s, m]) => ({ t, s, m }));
const F0 = () => [
  { name: 'Giá vàng', kind: 'word', fresh: 2, list: [['Vàng miếng giảm phiên thứ ba liên tiếp', 'CafeF', 12], ['Giá vàng thế giới xuống thấp nhất ba tuần, trong nước đồng loạt giảm theo', 'Bnews', 34], ['Người mua vàng nhẫn xếp hàng ít hơn đầu tháng', 'VTC News', 180], ['Chênh lệch trong nước và thế giới thu hẹp', 'Thanh Niên', 320]] },
  { name: 'ollama/ollama', kind: 'repo', fresh: 1, list: [['v0.41.0', 'GitHub', 95], ['v0.40.25', 'GitHub', 4300], ['v0.40.24', 'GitHub', 8700]] },
  { name: 'Bóng đá', kind: 'word', fresh: 0, list: [['Đội tuyển chốt danh sách tập trung tháng 1', 'Bóng Đá Plus', 210], ['Vòng 12 V-League: hai trận dời giờ vì mưa', 'Tuổi Trẻ', 400], ['Sân Mỹ Đình thay mặt cỏ trước Tết', 'VnExpress', 900]] },
  { name: 'hnrss.org/frontpage', kind: 'feed', fresh: 0, list: [['Show HN: A tiny static site generator', 'hnrss.org', 150], ['Why your build cache keeps missing', 'hnrss.org', 260], ['The quiet return of plain text', 'hnrss.org', 510]] },
].map(f => ({ ...f, list: f.list.map(([t, s, m]) => ({ t, s, m })) }));
const ago = m => m < 60 ? `${m} phút trước` : m < 1440 ? `${Math.floor(m / 60)} giờ trước` : `${Math.floor(m / 1440)} ngày trước`;
const agoS = m => m < 60 ? `${m} phút` : m < 1440 ? `${Math.floor(m / 60)} giờ` : `${Math.floor(m / 1440)} ngày`;
const esc = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
const TOLD = { weather: ['Thời tiết', 'Open-Meteo biết toạ độ thành phố.', 'part'], news: ['Tin tức', 'Đọc thẳng từ các trang báo.', 'news'], follow: ['Theo dõi', 'Google News biết từ bạn theo dõi.', 'word'] };
const S = { st: 'ok', on: {}, follows: [], sel: 'news', adding: false, toast: null, open: null };
const setState = st => { Object.assign(S, { st, on: { weather: st !== 'off', news: st !== 'off', follow: st !== 'off' }, follows: ['empty', 'off'].includes(st) ? [] : F0(), sel: 'news', adding: false, toast: null, open: null, more: false }); window.onState?.(st) };
const isOld = () => S.st === 'old', unread = () => S.follows.reduce((a, f) => a + f.fresh, 0);
const headline = (h, fresh, k) => `<a class="h${fresh ? ' new' : ''}" href="https://example.com/" data-act="read" data-src="${esc(h.s)}" data-k="${k}" title="${esc(h.t)}"><b>${fresh ? '<span class="vh">Mới: </span>' : ''}${esc(h.t)}</b><span>${esc(h.s)} · ${ago(h.m)}</span>${ic('out')}</a>`;
const hours = () => `<ul class="hrs${isOld() ? ' old' : ''}" aria-label="8 giờ tới">${W.hours.map(([h, t, r]) => `<li class="${r >= 60 ? 'wet' : ''}" title="${h} giờ: ${t}°, mưa ${r}%"><b>${t}°</b><div class="bar"><i style="height:${Math.max(2, r * .34)}px"></i>${r >= 50 ? `<em style="bottom:${r * .34 + 1}px">${r}%</em>` : ''}</div><span>${h}h</span></li>`).join('')}</ul>`;
const offCards = () => `<ul class="offl">${Object.entries(TOLD).map(([k, [n, p, i]]) => `<li>${k === 'weather' ? wx(i, 40) : `<span style="display:grid;place-items:center;height:40px" class="q"><svg class="i" style="width:24px;height:24px;stroke-width:1.200" viewBox="0 0 16 16" aria-hidden="true">${P[i]}</svg></span>`}<div><b>${n}</b><p>${p}</p></div><button class="sw" role="switch" aria-checked="${!!S.on[k]}" aria-label="${n}" data-act="on" data-v="${k}" data-k="on-${k}"></button></li>`).join('')}</ul>`;
const oldLine = () => isOld() ? `<div class="warnl" role="status">${ic('off')}Mất mạng · 09:12<button class="bt" data-act="retry" data-k="retry">Thử lại</button></div>` : '';
const addForm = () => `<form class="add" data-act="addform"><label class="vh" for="what">Theo dõi gì</label><input id="what" autocomplete="off" placeholder="VD: Giá vàng, link RSS, ollama/ollama" data-k="what"><button class="bt main">Theo dõi</button></form>`;
const examples = () => `<div class="ex">${['Giá vàng', 'Bóng đá', 'ollama/ollama'].filter(n => !S.follows.some(f => f.name === n)).map(n => `<button class="bt" data-act="add" data-v="${n}" data-k="ex-${n}">${n}</button>`).join('')}</div>`;
const toast = () => S.toast ? `<div class="toast" role="status">${esc(S.toast.t)}${S.toast.undo ? '<button class="bt" data-act="undo" data-k="undo">Hoàn tác</button>' : ''}</div>` : '';
let timer; const say = (t, undo) => { S.toast = { t, undo }; clearTimeout(timer); timer = setTimeout(() => { S.toast = null; draw() }, 6000) };
const ACT = {
  read(e) { say(`Mở trong trình duyệt: ${e.dataset.src}`) }, retry() { setState('loading'); setTimeout(() => { setState('ok'); draw() }, 900) },
  on(e) { const k = e.dataset.v; S.on[k] = !S.on[k]; S.st = 'ok'; if (k === 'follow' && S.on[k]) { S.sel = 'add'; S.adding = true } },
  add(e) { addTopic(e.dataset.v) }, adding() { S.adding = !S.adding; S.focus = S.adding && 'what' },
  drop(e) { const i = S.follows.findIndex(f => f.name === e.dataset.v), f = S.follows[i]; S.follows.splice(i, 1); if (S.sel === f.name) S.sel = 'news'; say(`Đã bỏ theo dõi ${f.name}`, () => S.follows.splice(i, 0, f)); S.focus = 'undo' },
  undo() { S.toast.undo(); S.toast = null },
  pick(e) { const was = S.follows.find(f => f.name === S.sel); if (was) was.fresh = 0; S.sel = e.dataset.v; S.adding = false },
  open(e) { const f = S.follows.find(f => f.name === S.open); if (f) f.fresh = 0; S.open = S.open === e.dataset.v ? null : e.dataset.v }, more() { S.more = !S.more }, none() {},
};
function addTopic(n) {
  S.on.follow = true;
  n = n.trim(); if (!n) return; const had = F0().find(f => f.name.toLowerCase() === n.toLowerCase());
  if (S.follows.some(f => f.name.toLowerCase() === n.toLowerCase())) return say(`Bạn đang theo dõi ${n} rồi`);
  const f = had ? { ...had, fresh: 0 } : { name: n, kind: n.includes('://') ? 'feed' : n.includes('/') ? 'repo' : 'word', fresh: 0, list: [{ t: `Bài gần nhất về ${n}`, s: 'Google News', m: 22 }] };
  S.follows.push(f); S.adding = false; S.sel = f.name; S.open = f.name; S.st = 'ok'; say(`Đã theo dõi ${n}`);
}
let view, root;
function draw() {
  const k = S.focus || document.activeElement?.dataset?.k, sc = [...root.querySelectorAll('.sc')].map(e => [e.scrollTop, e.scrollLeft]); S.focus = null;
  root.innerHTML = view(); root.querySelectorAll('.sc').forEach((e, i) => sc[i] && ([e.scrollTop, e.scrollLeft] = sc[i]));
  if (k) (root.querySelector(`[data-k="${CSS.escape(k)}"]`) || root.querySelector('[data-home]'))?.focus({ preventScroll: true });
  document.querySelectorAll('.ctl [data-st]').forEach(b => b.setAttribute('aria-pressed', b.dataset.st === S.st)); window.onDraw?.(); root.querySelectorAll('.sc').forEach(moreBelow);
}
// A round arrow at the foot of a list that goes on; gone near its end.
function moreBelow(e) {
  const b = Object.assign(document.createElement('button'), { className: 'dn', innerHTML: ic('down'), title: 'Xem tiếp', onclick: () => e.scrollBy({ top: e.clientHeight * .7, behavior: 'smooth' }) }); b.setAttribute('aria-label', 'Xem tiếp'); e.append(b);
  const f = () => { b.style.visibility = e.scrollHeight - e.clientHeight - e.scrollTop > 20 ? '' : 'hidden' }; e.onscroll = f; f();
}
function boot(title, about, width, v) {
  view = v; const q = new URLSearchParams(location.search), t = q.get('t') || 'dark'; document.documentElement.dataset.t = t; if (q.has('bare')) document.body.classList.add('bare');
  document.body.insertAdjacentHTML('beforeend', `<header class="top" style="max-width:${width}px"><h1>${title}</h1><p>${about}</p><div class="ctl">${[['ok', 'Bình thường'], ['off', 'Đang tắt'], ['empty', 'Chưa theo dõi gì'], ['loading', 'Đang tải'], ['old', 'Mất mạng']].map(([k, n]) => `<button data-st="${k}">${n}</button>`).join('')}<i></i>${[['dark', 'Tối'], ['light', 'Sáng']].map(([k, n]) => `<button data-th="${k}" aria-pressed="${k === t}">${n}</button>`).join('')}</div></header><main></main>`);
  root = document.querySelector('main'); setState(q.get('s') || 'ok'); draw();
  setTimeout(() => (q.get('click') || '').split(',').filter(Boolean).forEach(k => root.querySelector(`[data-k="${CSS.escape(k)}"]`)?.click()));   // ?click=…: a state reached by pressing, for screenshots
  document.addEventListener('click', e => {
    const b = e.target.closest('[data-st],[data-th],[data-act]'); if (!b || b.tagName === 'FORM') return;
    if (b.dataset.st) setState(b.dataset.st); else if (b.dataset.th) { document.documentElement.dataset.t = b.dataset.th; document.querySelectorAll('[data-th]').forEach(x => x.setAttribute('aria-pressed', x === b)) }
    else { if (b.tagName === 'A') e.preventDefault(); ({ ...ACT, ...window.MORE })[b.dataset.act](b) } draw();
  });
  document.addEventListener('submit', e => { e.preventDefault(); const i = e.target.querySelector('input'); (window.onSubmit || addTopic)(i.value); draw() });
}
