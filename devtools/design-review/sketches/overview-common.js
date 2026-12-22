/* Shared by the three Overview sketches: sample readings, icons, small charts, the controls above the panel. */
const $ = s => document.querySelector(s), clamp = (v, a, b) => Math.max(a, Math.min(b, v));
const LOOKS = [['smoke', 'Kính khói'], ['graphite', 'Than chì'], ['dial', 'Mặt đồng hồ'], ['system', 'Hệ thống'], ['paper', 'Giấy'], ['phosphor', 'Phosphor']];
const q = new URLSearchParams(location.search);
const ST = { look: q.get('look') || 'smoke', state: q.get('state') || 'day', min: +(q.get('min') || 1003) };
const HAB = [['h1', 'Uống một cốc nước', 420, 1], ['h2', 'Đọc 10 trang sách', 750, 1], ['h3', 'Đi bộ 15 phút', 1050, 0], ['h4', 'Viết 3 dòng nhật ký', 1290, 0], ['h5', 'Tắt màn hình', 1380, 0]].map(([id, text, at, done]) => ({ id, text, at, done: !!done }));
const wave = (a, b, p, o = 0) => Array.from({ length: 60 }, (_, i) => clamp(a + b * Math.sin((i + o) / p) + b * .55 * Math.sin((i + o) / 2.3) + b * .3 * Math.sin(i * 1.7), 1, 1e9));
const HOT = () => ST.state === 'hot';
function data() {
  const hot = HOT(), c = hot ? wave(78, 14, 7) : wave(30, 14, 7);
  return { cpu: c, ram: hot ? 91 : 65, ramUsed: hot ? 58.2 : 41.8, ramTotal: 64, cpuC: hot ? 97 : 58, gpu: hot ? wave(70, 12, 9) : wave(22, 12, 9), watts: hot ? wave(44, 8, 6) : wave(14, 5, 6),
    rx: wave(8e5, 6e5, 5), tx: wave(9e4, 5e4, 6), disk: 58, diskFree: 412, bat: 87, quota: hot ? 96 : 61, week: 64, quotaLine: hot ? 'cạn sau ~11 giờ' : 'đủ tới lúc reset',
    awake: hot ? 8 : 4, waiting: hot ? 6 : ST.state === 'day' ? 1 : 0, ports: 5, look: hot ? 2 : 0, health: hot ? 1 : 0 };
}
const lv = (v, a, b) => v >= b ? 'bad' : v >= a ? 'warn' : 'ok', MARK = { ok: '', warn: '△ ', bad: '▲ ' };
const T = m => `${String(Math.floor(m / 60) % 24).padStart(2, '0')}:${String(Math.floor(m % 60)).padStart(2, '0')}`;
const inFor = m => m < 60 ? `còn ${m} phút` : `còn ${Math.floor(m / 60)} giờ${m % 60 ? ` ${m % 60} phút` : ''}`;
const habits = () => ST.state === 'none' ? [] : HAB;
/* What to do next, in this order: sessions waiting for the user, a habit past its hour, the next habit, nothing left. */
function next(d) {
  const h = habits(), left = h.filter(x => !x.done), late = left.filter(x => x.at < ST.min).at(-1), n = left.find(x => x.at >= ST.min);
  if (d.waiting) return { big: `${d.waiting} phiên Claude chờ bạn`, why: 'Đang dừng để hỏi', btn: 'Xem phiên', lv: 'warn' };
  if (late) return { big: late.text, why: `Hẹn ${T(late.at)}, đã quá giờ`, btn: 'Đánh dấu xong', id: late.id, lv: 'warn' };
  if (n) return { big: n.text, why: `${T(n.at)} · ${inFor(n.at - ST.min)}`, btn: 'Đánh dấu xong', id: n.id };
  if (h.length) return { big: 'Hôm nay xong hết rồi', why: `${h.length}/${h.length} thói quen`, btn: 'Xem tuần này' };
  return { big: 'Bắt đầu một thói quen nhỏ', why: 'Mỗi ngày một việc, đúng một giờ', btn: 'Chọn thói quen' };
}
const P = { check: 'M4 10.5l4 4 8-9', ai: 'M10 3l1.6 4.4L16 9l-4.4 1.6L10 15l-1.6-4.4L4 9l4.4-1.6z', term: 'M3 4.5h14v11H3zM6 8l2 2-2 2M10 12h3', chip: 'M6 6h8v8H6zM8 3v3M12 3v3M8 14v3M12 14v3M3 8h3M3 12h3M14 8h3M14 12h3', ram: 'M3 6h14v7H3zM6 8.5v2M9 8.5v2M12 8.5v2M5 13v2M15 13v2', disk: 'M3 5h14v10H3zM3 11.5h14M13.5 13.2h1', wifi: 'M3 8a10 10 0 0 1 14 0M5.5 10.8a6.4 6.4 0 0 1 9 0M8 13.5a2.8 2.8 0 0 1 4 0', batt: 'M3 7h12v6H3zM17 9v2', port: 'M4 5h12v10h-3v-2H7v2H4z', pulse: 'M3 10h3.5l2-5 3 10 2-5H17', slid: 'M3 6h8M15 6h2M3 14h2M9 14h8M11 4v4M5 12v4', bolt: 'M11 3L5 11h4l-1 6 6-8h-4z' };
const ic = k => `<svg class="ic" viewBox="0 0 20 20" aria-hidden="true"><path d="${P[k]}"/></svg>`;
const fmtR = v => v >= 1e6 ? `${(v / 1e6).toFixed(1).replace('.', ',')} MB/s` : `${Math.round(v / 1e3)} KB/s`;
/* Two minutes as a filled line, the way the System page draws it. */
const area = (a, max, h = 40, c = 'var(--c1)') => { const p = a.map((v, i) => `${i ? 'L' : 'M'}${(i * 200 / 59).toFixed(1)} ${(h - 1 - Math.min(v / max, 1) * (h - 3)).toFixed(1)}`).join(''); return `<path d="${p}V${h}H0Z" fill="${c}" opacity=".22"/><path d="${p}" fill="none" stroke="${c}" stroke-width="1.8" stroke-linejoin="round" vector-effect="non-scaling-stroke"/>` };
const chart = (inner, h = 40) => `<svg class="ch" viewBox="0 0 200 ${h}" preserveAspectRatio="none" aria-hidden="true">${inner}</svg>`;
/* The sky by the clock: [minute, dark look top, dark look low, light look top, light look low] */
const SKY = [[0, '#0E1230', '#1D2148', '#2B2F63', '#4A4C86'], [300, '#141A3E', '#3A2C58', '#3A3F7C', '#8A6A9E'], [375, '#27305E', '#8A4F5E', '#93A6D8', '#F6C6B4'], [480, '#1C4468', '#3E6E86', '#9CCBEC', '#DCEEF6'], [720, '#17507A', '#3C7F9C', '#8CC4EE', '#D3EAF8'], [930, '#22497A', '#6A7C98', '#9FC3EA', '#EADFD6'], [1050, '#35376E', '#A8603F', '#A9A8DA', '#F9C39A'], [1110, '#262858', '#84475A', '#6C6AAE', '#E39A93'], [1200, '#12163A', '#2A2A58', '#33376F', '#5E5A97'], [1440, '#0E1230', '#1D2148', '#2B2F63', '#4A4C86']];
const hex = h => [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16)), mixH = (a, b, k) => '#' + hex(a).map((v, i) => Math.round(v + (hex(b)[i] - v) * k).toString(16).padStart(2, '0')).join('');
const isLight = () => ['system', 'paper'].includes(ST.look) && !(ST.look === 'system' && matchMedia('(prefers-color-scheme:dark)').matches);
function sky(m) { const i = SKY.findIndex(s => s[0] > m), a = SKY[i - 1], b = SKY[i], k = (m - a[0]) / (b[0] - a[0]), o = isLight() ? 3 : 1; const top = mixH(a[o], b[o], k), low = mixH(a[o + 1], b[o + 1], k); const [r, g, bl] = hex(top); return { top, low, light: .3 * r + .59 * g + .11 * bl > 140 } }
const night = m => m < 330 || m >= 1095;
let paint = () => {};
function look() { const h = document.documentElement; ST.look === 'system' ? delete h.dataset.theme : h.dataset.theme = ST.look; }
function boot(name, idea, draw) {
  document.title = name;
  const stage = document.createElement('div'); stage.innerHTML = `<header class="tb"><h1>${name}</h1><p>${idea}</p>
    <div class="ctl" role="group" aria-label="Giao diện">${LOOKS.map(([k, n]) => `<button type="button" data-look="${k}">${n}</button>`).join('')}</div>
    <div class="ctl" role="group" aria-label="Tình huống">${[['day', 'Ngày thường'], ['hot', 'Máy căng, nhiều phiên chờ'], ['none', 'Chưa có thói quen']].map(([k, n]) => `<button type="button" data-state="${k}">${n}</button>`).join('')}</div>
    <label class="tm">Giờ <input type="range" min="0" max="1439" step="1" id="min"><output id="minOut"></output></label></header>
    <section class="panel"><div class="ph"><h2>Tổng quan</h2><span>Thứ Ba, 22/12</span><button type="button" class="b">${ic('slid')}Tuỳ chỉnh</button></div><div class="pb" id="pb"></div></section><p class="nt">Số liệu trong phác thảo là số mẫu.</p>`;
  document.body.append(stage);
  paint = () => { look(); document.querySelectorAll('[data-look]').forEach(b => b.setAttribute('aria-pressed', b.dataset.look === ST.look)); document.querySelectorAll('[data-state]').forEach(b => b.setAttribute('aria-pressed', b.dataset.state === ST.state)); $('#min').value = ST.min; $('#minOut').textContent = T(ST.min); $('#pb').innerHTML = draw(data()) };
  stage.addEventListener('click', e => { const b = e.target.closest('button'); if (!b) return; if (b.dataset.look) ST.look = b.dataset.look; else if (b.dataset.state) ST.state = b.dataset.state; else if (b.dataset.mark) { const h = HAB.find(x => x.id === b.dataset.mark); h.done = !h.done } else return; const f = b.dataset.mark; paint(); if (f) document.querySelector(`[data-mark=${f}]`)?.focus() });
  $('#min').addEventListener('input', e => { ST.min = +e.target.value; document.body.classList.add('still'); paint() });
  if (q.has('bare')) document.body.classList.add('bare');
  paint();
}
