'use strict';
/* GameTune - interface web (100 % locale) */

const TOKEN = new URLSearchParams(location.search).get('t') || '';
const $ = (s, r = document) => r.querySelector(s);
const $$ = (s, r = document) => Array.from(r.querySelectorAll(s));
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const arr = x => Array.isArray(x) ? x : (x == null ? [] : [x]);
const sleep = ms => new Promise(r => setTimeout(r, ms));
const store = {
  get(k, d) { try { const v = localStorage.getItem('gt.' + k); return v == null ? d : JSON.parse(v); } catch { return d; } },
  set(k, v) { try { localStorage.setItem('gt.' + k, JSON.stringify(v)); } catch { } }
};

async function api(name, body) {
  const r = await fetch('/api/' + name, {
    method: 'POST', headers: { 'Content-Type': 'application/json', 'X-GT-Token': TOKEN }, body: JSON.stringify(body || {})
  });
  let j = null; try { j = await r.json(); } catch { }
  if (!r.ok) throw new Error((j && j.error) || ('Erreur ' + r.status));
  return j;
}

// lecture longue : le moteur travaille en arrière-plan, on redemande jusqu'au résultat
async function bg(job, refresh = false) {
  let r = await api('bg', { job, refresh });
  while (!r.Done) { await sleep(150); r = await api('bg', { job }); }
  return r.Data;
}

function fmtSize(b) {
  b = Number(b) || 0;
  if (b >= 1073741824) return (b / 1073741824).toFixed(2).replace('.', ',') + ' Go';
  if (b >= 1048576) return (b / 1048576).toFixed(1).replace('.', ',') + ' Mo';
  if (b >= 1024) return Math.round(b / 1024) + ' Ko';
  return b + ' o';
}
function hue(s) { let h = 0; for (const c of String(s)) h = (h * 31 + c.charCodeAt(0)) % 360; return h; }
function initials(s) { return String(s).split(/[\s:\-_]+/).filter(Boolean).slice(0, 2).map(w => w[0]).join('').toUpperCase(); }

/* ------------------------------------------------------------ icônes (dessin maison) */
const ICONS = {
  home: '<path d="M3 10.5 12 3l9 7.5V20a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z"/>',
  boost: '<path d="M5.5 15.5c-1.6 1.6-2 5-2 5s3.4-.4 5-2"/><path d="M9.5 16.5 7.5 14.5c1.3-4.4 5-9 12-10.5-1.5 7-6.1 10.7-10 12.5z"/><circle cx="15" cy="9" r="1.6"/>',
  checkup: '<path d="M3 12h4l2.5-6 4 12 2.5-6H21"/>',
  health: '<path d="M12 20s-7.6-4.6-9-9.4C2 7.2 4.2 4.5 7.2 4.5c2 0 3.6 1.1 4.8 2.9 1.2-1.8 2.8-2.9 4.8-2.9 3 0 5.2 2.7 4.2 6.1-1.4 4.8-9 9.4-9 9.4z"/><path d="M6.8 11.8h2.4l1.5-2.6 2.3 4.6 1.3-2h2.9"/>',
  apps: '<rect x="3.5" y="3.5" width="7" height="7" rx="2"/><rect x="13.5" y="3.5" width="7" height="7" rx="2"/><rect x="3.5" y="13.5" width="7" height="7" rx="2"/><path d="m14.5 14.5 5 5M19.5 14.5l-5 5"/>',
  file: '<path d="M6 3h8l4.5 4.5V20a1 1 0 0 1-1 1H6a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1z"/><path d="M14 3v5h4.5"/>',
  open: '<path d="M14 4h6v6M20 4l-9 9"/><path d="M18 14v5a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1h5"/>',
  down: '<path d="m6 9.5 6 6 6-6"/>',
  right: '<path d="m9.5 6 6 6-6 6"/>',
  info: '<circle cx="12" cy="12" r="9"/><path d="M12 11v5.5M12 7.6h.01"/>',
  games: '<path d="M7 8h10a5 5 0 0 1 4.9 6l-.5 2.4a2.5 2.5 0 0 1-4.3 1.2L15 15H9l-2.1 2.6a2.5 2.5 0 0 1-4.3-1.2L2.1 14A5 5 0 0 1 7 8z"/><path d="M7.5 11v3M6 12.5h3"/><path d="M16 11.2h.01M17.6 13.6h.01" stroke-width="2.6"/>',
  hardware: '<rect x="6" y="6" width="12" height="12" rx="2"/><rect x="9.5" y="9.5" width="5" height="5" rx="1"/><path d="M9 2v4M15 2v4M9 18v4M15 18v4M2 9h4M2 15h4M18 9h4M18 15h4"/>',
  startup: '<path d="M12 3v8"/><path d="M6.3 6.6a8 8 0 1 0 11.4 0"/>',
  security: '<path d="M12 3l8 3v6c0 4.8-3.4 8.2-8 9-4.6-.8-8-4.2-8-9V6z"/><path d="m8.8 12 2.2 2.2 4.2-4.4"/>',
  cpu: '<rect x="6" y="6" width="12" height="12" rx="2"/><rect x="9.5" y="9.5" width="5" height="5" rx="1"/><path d="M9 2v4M15 2v4M9 18v4M15 18v4M2 9h4M2 15h4M18 9h4M18 15h4"/>',
  gpu: '<rect x="2" y="6" width="20" height="12" rx="2"/><circle cx="9" cy="12" r="3"/><path d="M15 10h4M15 14h4M5 18v2.5"/>',
  ram: '<rect x="2" y="7" width="20" height="10" rx="1.5"/><path d="M6 10v4M10 10v4M14 10v4M18 10v4M5 17v3M19 17v3"/>',
  disk: '<ellipse cx="12" cy="6" rx="8" ry="3"/><path d="M4 6v12c0 1.7 3.6 3 8 3s8-1.3 8-3V6"/><path d="M4 12c0 1.7 3.6 3 8 3s8-1.3 8-3"/>',
  board: '<rect x="3" y="3" width="18" height="18" rx="2"/><path d="M7 7h4v4H7zM15 7h2M15 11h2M7 15h10"/>',
  monitor: '<rect x="2" y="4" width="20" height="13" rx="2"/><path d="M8 21h8M12 17v4"/>',
  net: '<path d="M2 9a15 15 0 0 1 20 0M5 12.5a10 10 0 0 1 14 0M8.5 16a5 5 0 0 1 7 0"/><circle cx="12" cy="19.5" r="1"/>',
  battery: '<rect x="2" y="7" width="17" height="10" rx="2"/><path d="M22 11v2M6 10v4M10 10v4"/>',
  windows: '<path d="M3 5.5 10.5 4.5v7H3zM13 4.2 21 3v8.5h-8zM3 13h7.5v7L3 19zM13 13h8v8l-8-1.2z"/>',
  play: '<path d="M7 4.5v15l12-7.5z" fill="currentColor"/>',
  folder: '<path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>',
  sliders: '<path d="M4 6h10M18 6h2M4 12h4M12 12h8M4 18h12M20 18h0"/><circle cx="16" cy="6" r="2"/><circle cx="10" cy="12" r="2"/><circle cx="18" cy="18" r="2"/>',
  refresh: '<path d="M20 11a8 8 0 1 0-2.3 5.7"/><path d="M20 4v7h-7"/>',
  zap: '<path d="M13 2 4 14h7l-1 8 9-12h-7z"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  trash: '<path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13"/>',
  undo: '<path d="M9 14 4 9l5-5"/><path d="M4 9h10a6 6 0 0 1 0 12h-3"/>',
  check: '<path d="m5 12.5 4.5 4.5L19 7"/>',
  search: '<circle cx="11" cy="11" r="6.5"/><path d="m16 16 4.5 4.5"/>',
  lock: '<rect x="5" y="10.5" width="14" height="10" rx="2"/><path d="M8.5 10.5V7.5a3.5 3.5 0 0 1 7 0v3M12 14.5v2"/>',
  alert: '<path d="M12 3.5 21.5 20h-19z"/><path d="M12 10v4.5M12 17.3h.01"/>'
};
const icon = (n, extra = '') => `<svg viewBox="0 0 24 24" ${extra}>${ICONS[n] || ''}</svg>`;

/* ------------------------------------------------------------ état */
const S = {
  init: null, tweaks: null, tweaksLoading: null, tab: 'Toutes', search: '',
  checkup: null, sizes: null, sel: new Set(store.get('checkupSel', null) || []), selInit: store.get('checkupSel', null) !== null, checkupRunning: false,
  games: null, profiles: null, gamesTab: 'lib',
  hist: [], load: null, liveEnd: null, boost: 0,
  secTab: 'restore', health: null, sys: null,
  apps: null, appHidden: 0, appTab: 'sug', appSearch: '', appSel: new Set(), appBusy: false,
  storage: null, stDrive: null, stTab: 'dirs', stPath: []
};
const settings = { get rp() { return store.get('autoRp', true); }, set rp(v) { store.set('autoRp', v); } };
const COLORS = { cpu: '#1fb573', gpu: '#4a8fe8', ram: '#c98a1e' };
const calm = matchMedia('(prefers-reduced-motion: reduce)');
const plural = (n, one, many) => n > 1 ? many : one;
const fr = n => String(n).replace('.', ',');

/* ------------------------------------------------------------ animations */
// apparition en cascade des enfants d'un conteneur (une seule fois, pas à chaque mise à jour)
function reveal(el) {
  if (!el) return;
  Array.from(el.children).forEach((c, i) => c.style.setProperty('--i', i));
  el.classList.add('reveal');
  setTimeout(() => el.classList.remove('reveal'), 1200);
}
// compteur qui glisse vers sa nouvelle valeur
function tweenNum(el, to, ms = 700) {
  if (!el) return;
  const from = Number(el.dataset.v || 0); el.dataset.v = to;
  cancelAnimationFrame(el._raf);
  if (from === to || calm.matches || document.hidden) { el.textContent = to; return; }
  const t0 = performance.now();
  const step = now => {
    const p = Math.min(1, (now - t0) / ms), e = 1 - Math.pow(1 - p, 3);
    el.textContent = Math.round(from + (to - from) * e);
    if (p < 1) el._raf = requestAnimationFrame(step);
  };
  el._raf = requestAnimationFrame(step);
}
// reflet des panneaux : suit la souris
let litRaf = 0;
document.addEventListener('pointermove', e => {
  if (litRaf) return;
  litRaf = requestAnimationFrame(() => {
    litRaf = 0;
    const g = e.target.closest?.('.glass'); if (!g) return;
    const r = g.getBoundingClientRect();
    g.style.setProperty('--mx', (e.clientX - r.left) + 'px'); g.style.setProperty('--my', (e.clientY - r.top) + 'px');
  });
}, { passive: true });
// en jeu (fenêtre inactive), l'ambiance animée est mise en pause
addEventListener('blur', () => document.body.classList.add('idle'));
addEventListener('focus', () => document.body.classList.remove('idle'));

/* ------------------------------------------------------------ notifications / fenêtres */
function toast(title, text = '', kind = 'ok', ms = 4200) {
  const t = document.createElement('div');
  t.className = 'toast ' + (kind === 'ok' ? '' : kind);
  t.innerHTML = `${icon(kind === 'ok' ? 'check' : 'alert')}<b>${esc(title)}</b>${text ? `<span>${esc(text)}</span>` : ''}`;
  $('#toasts').appendChild(t);
  setTimeout(() => { t.classList.add('out'); setTimeout(() => t.remove(), 260); }, ms);
}
let modalSeq = 0;
function modal(html, onMount) {
  return new Promise(resolve => {
    const m = $('#modal'), box = $('#modalBox'), seq = ++modalSeq, back = document.activeElement;
    box.innerHTML = html;
    m.classList.remove('hidden');
    const close = v => {
      m.classList.add('hidden'); document.removeEventListener('keydown', key); m.onpointerdown = null;
      setTimeout(() => { if (seq === modalSeq) box.innerHTML = ''; }, 260);
      back?.focus?.(); resolve(v);
    };
    const key = e => { if (e.key === 'Escape') close(null); };
    document.addEventListener('keydown', key);
    m.onpointerdown = e => { if (e.target === m) close(null); };
    $$('[data-close]', box).forEach(b => b.onclick = () => close(b.dataset.close === 'ok' ? true : null));
    if (onMount) onMount(box, close);
    ($('input[type=text]', box) || $('.actions button:last-child', box))?.focus();
  });
}
function confirmBox(title, text, ok = 'Confirmer', danger = false, items = null) {
  return modal(`<h2 id="modalTitle">${esc(title)}</h2><p>${esc(text)}</p>
    ${items ? `<ul tabindex="0">${items.map(i => `<li>${esc(i)}</li>`).join('')}</ul>` : ''}
    <div class="actions"><button class="btn" data-close="cancel">Annuler</button>
    <button class="${danger ? 'btn danger' : 'cta'}" data-close="ok">${esc(ok)}</button></div>`);
}

/* ------------------------------------------------------------ graphiques (canvas) */
function fitCanvas(c) {
  const d = window.devicePixelRatio || 1, w = c.clientWidth, h = c.clientHeight;
  if (c.width !== Math.round(w * d) || c.height !== Math.round(h * d)) { c.width = Math.round(w * d); c.height = Math.round(h * d); }
  const ctx = c.getContext('2d'); ctx.setTransform(d, 0, 0, d, 0, 0);
  return [ctx, w, h];
}
const PLOT = { l: 40, r: 8, t: 10, b: 24 };
/* o : { x0, x1, yMax, ticks, fmt, xl, xr, series:[{color, pts:[[x,y]], end}], hover } */
function plot(c, o) {
  const [ctx, w, h] = fitCanvas(c); if (!w || !h) return;
  const { l, r, t, b } = PLOT;
  const X = v => l + (v - o.x0) / Math.max(1e-6, o.x1 - o.x0) * (w - l - r), Y = v => h - b - Math.min(1, v / o.yMax) * (h - t - b);
  ctx.clearRect(0, 0, w, h);
  ctx.font = '11.5px "Segoe UI Variable Text","Segoe UI",sans-serif'; ctx.fillStyle = '#8793a0'; ctx.lineWidth = 1; ctx.textBaseline = 'middle';
  for (const v of o.ticks) {
    const y = Math.round(Y(v)) + .5;
    ctx.strokeStyle = v === 0 ? 'rgba(255,255,255,.14)' : 'rgba(255,255,255,.06)';
    ctx.beginPath(); ctx.moveTo(l, y); ctx.lineTo(w - r, y); ctx.stroke();
    ctx.textAlign = 'right'; ctx.fillText(o.fmt(v), l - 8, y);
  }
  ctx.textAlign = 'left'; ctx.fillText(o.xl, l, h - 8); ctx.textAlign = 'right'; ctx.fillText(o.xr, w - r, h - 8);
  if (o.hover != null) {
    const x = Math.round(X(o.hover)) + .5; ctx.strokeStyle = 'rgba(255,255,255,.28)';
    ctx.beginPath(); ctx.moveTo(x, t); ctx.lineTo(x, h - b); ctx.stroke();
  }
  ctx.save(); ctx.beginPath(); ctx.rect(l, 0, w - l, h - b + 2); ctx.clip();
  ctx.lineWidth = 2; ctx.lineJoin = 'round'; ctx.lineCap = 'round';
  for (const s of o.series) {
    if (s.pts.length < 2) continue;
    const clipR = X(o.x1);
    ctx.save(); ctx.beginPath(); ctx.rect(l, 0, clipR - l, h); ctx.clip();
    ctx.beginPath(); s.pts.forEach(([x, y], i) => i ? ctx.lineTo(X(x), Y(y)) : ctx.moveTo(X(x), Y(y)));
    ctx.strokeStyle = s.color; ctx.stroke(); ctx.restore();
  }
  const dot = (x, y, color) => { ctx.beginPath(); ctx.arc(x, y, 4, 0, 7); ctx.fillStyle = color; ctx.fill(); ctx.lineWidth = 2; ctx.strokeStyle = '#151d25'; ctx.stroke(); };
  for (const s of o.series) {
    if (o.hover != null) { const p = s.pts.find(q => q[0] === o.hover); if (p) dot(X(p[0]), Y(p[1]), s.color); }
    else if (s.end != null) dot(X(o.x1) - 4, Y(s.end), s.color);
  }
  ctx.restore();
}
/* survol : viseur calé sur la mesure la plus proche + bulle ; flèches gauche/droite au clavier */
function hoverPlot(canvas, view, draw, rows) {
  const tip = document.createElement('div'); tip.className = 'tipbox'; canvas.parentElement.appendChild(tip);
  let cur = null;
  const show = x => {
    cur = x; draw(x);
    if (x == null) { tip.classList.remove('show'); return; }
    const { title, items } = rows(x);
    tip.textContent = '';
    const h = document.createElement('div'); h.className = 't'; h.textContent = title; tip.appendChild(h);
    for (const it of items) {
      const r = document.createElement('div'); r.className = 'r';
      const i = document.createElement('i'); i.style.background = it.color;
      const b = document.createElement('b'); b.textContent = it.value;
      const s = document.createElement('span'); s.textContent = it.name;
      r.append(i, b, s); tip.appendChild(r);
    }
    const v = view(), w = canvas.clientWidth, px = PLOT.l + (x - v.x0) / (v.x1 - v.x0) * (w - PLOT.l - PLOT.r), tw = tip.offsetWidth;
    tip.style.left = (px + 14 + tw > w ? px - tw - 14 : px + 14) + 'px'; tip.classList.add('show');
  };
  const nearest = x => view().xs.reduce((a, b) => Math.abs(b - x) < Math.abs(a - x) ? b : a);
  canvas.onpointermove = e => {
    const v = view(); if (!v || !v.xs.length) return;
    const r = canvas.getBoundingClientRect();
    show(nearest(v.x0 + (e.clientX - r.left - PLOT.l) / (r.width - PLOT.l - PLOT.r) * (v.x1 - v.x0)));
  };
  canvas.onpointerleave = canvas.onblur = () => show(null);
  canvas.onkeydown = e => {
    if (e.key !== 'ArrowLeft' && e.key !== 'ArrowRight') return;
    const v = view(); if (!v || !v.xs.length) return; e.preventDefault();
    let i = cur == null ? v.xs.length : v.xs.indexOf(nearest(cur)); i = Math.max(0, Math.min(v.xs.length - 1, i + (e.key === 'ArrowLeft' ? -1 : 1)));
    show(v.xs[i]);
  };
  return { get x() { return cur; }, show };
}

/* ------------------------------------------------------------ navigation */
const PAGES = [
  { id: 'home', label: 'Accueil', icon: 'home', render: renderHome },
  { id: 'boost', label: 'Optimisations', icon: 'boost', render: renderBoost },
  { id: 'checkup', label: 'Check-up', icon: 'checkup', render: renderCheckup },
  { id: 'health', label: 'Santé du PC', icon: 'health', render: renderHealth },
  { id: 'games', label: 'Jeux', icon: 'games', render: renderGames },
  { id: 'apps', label: 'Applications', icon: 'apps', render: renderApps },
  { id: 'storage', label: 'Stockage', icon: 'disk', render: renderStorage },
  { id: 'hardware', label: 'Matériel', icon: 'hardware', render: renderHardware },
  { id: 'startup', label: 'Démarrage', icon: 'startup', render: renderStartup },
  { id: 'security', label: 'Restauration', icon: 'security', render: renderSecurity }
];
let current = null, cleanup = [];

function buildNav() {
  $('#nav').innerHTML = '<div class="nav-ind"></div>' + PAGES.map(p => `<button class="nav-btn" data-page="${p.id}" title="${esc(p.label)}">${icon(p.icon)}<span class="lbl">${esc(p.label)}</span></button>`).join('');
  $$('.nav-btn').forEach(b => b.onclick = () => go(b.dataset.page));
}
function go(id) {
  cleanup.forEach(f => { try { f(); } catch { } }); cleanup = [];
  const changed = !current || current.id !== id;
  current = PAGES.find(p => p.id === id) || PAGES[0];
  store.set('page', current.id);
  $$('.nav-btn').forEach(b => { const on = b.dataset.page === current.id; b.classList.toggle('active', on); on ? b.setAttribute('aria-current', 'page') : b.removeAttribute('aria-current'); });
  $('.nav-ind').style.transform = `translateY(${PAGES.indexOf(current) * 42}px)`;
  $('#scroller').scrollTop = 0;
  const page = $('#page'); page.innerHTML = '';
  setHead(current.label); setTabs([]);
  if (changed) { const t = $('.head-txt'); t.classList.remove('swap'); void t.offsetWidth; t.classList.add('swap'); }
  current.render(page);
}
function setHead(title, sub = '', actions = '') { $('#title').textContent = title; $('#subtitle').innerHTML = sub; $('#actions').innerHTML = actions; }
let tabsPick = null;
function setTabs(tabs, active, onPick) {
  const el = $('#tabs'); tabsPick = onPick;
  const ids = tabs.map(t => t.id).join('|');
  if (el.dataset.ids !== ids) {
    el.dataset.ids = ids;
    el.innerHTML = tabs.length ? '<div class="seg-ind"></div>' + tabs.map(t => `<button class="tab" role="tab" data-tab="${esc(t.id)}">${esc(t.label)}<span class="count"></span></button>`).join('') : '';
    $$('.tab', el).forEach(b => b.onclick = () => tabsPick && tabsPick(b.dataset.tab));
  }
  $$('.tab', el).forEach((b, i) => {
    const on = tabs[i].id === active; b.classList.toggle('active', on); b.setAttribute('aria-selected', on);
    $('.count', b).textContent = tabs[i].count ?? '';
  });
  placeTab();
}
function placeTab() {
  const a = $('#tabs .tab.active'), ind = $('#tabs .seg-ind'); if (!a || !ind) return;
  ind.style.width = a.offsetWidth + 'px'; ind.style.transform = `translateX(${a.offsetLeft}px)`;
}
addEventListener('resize', () => { placeTab(); drawLive(); });
$('#scroller').addEventListener('scroll', e => $('#head').classList.toggle('scrolled', e.target.scrollTop > 8), { passive: true });

function updateBadges() {
  const b = $('.nav-btn[data-page="boost"]'); if (!b) return;
  const n = pending().length, old = $('.badge', b);
  if (!n) return old?.remove();
  if (old) old.textContent = n; else b.insertAdjacentHTML('beforeend', `<span class="badge" title="Optimisations recommandées à appliquer">${n}</span>`);
}

/* ------------------------------------------------------------ données partagées */
function loadTweaks(refresh = false) {
  if (S.tweaksLoading && !refresh) return S.tweaksLoading;
  S.tweaksLoading = bg('tweaks', refresh).then(r => { S.tweaks = arr(r); updateBadges(); return S.tweaks; })
    .finally(() => { S.tweaksLoading = null; });
  return S.tweaksLoading;
}
async function applyTweaks(ids, enable) {
  const r = await api(enable ? 'tweaks/apply' : 'tweaks/revert', { ids, restorePoint: enable && settings.rp });
  S.tweaks = arr(r.Status); updateBadges();
  if (r.RestorePointError) toast('Point de restauration non créé', 'La protection système est peut-être désactivée. Les optimisations restent annulables ici.', 'warn', 7000);
  const bad = arr(r.Results).filter(x => !x.Ok);
  bad.forEach(x => toast('Échec : ' + (S.tweaks.find(t => t.Id === x.Id)?.Name || x.Id), x.Error, 'err', 8000));
  if (r.Reboot) toast(r.Reboot === 'Redémarrage' ? 'Redémarrage conseillé' : 'Déconnexion conseillée', 'Certaines optimisations prennent effet après ' + (r.Reboot === 'Redémarrage' ? 'un redémarrage du PC.' : 'une reconnexion à Windows.'), 'warn', 6500);
  return { ok: arr(r.Results).length - bad.length, bad: bad.length };
}
// en place : actif dans Windows, ou appliqué par GameTune (même si Windows en bloque une partie)
const isOn = t => t.Active || t.Mine;
// recommandés qui concernent ce PC : la base du niveau d'optimisation
const advised = () => (S.tweaks || []).filter(t => t.Rec && !t.Na);
const pending = () => advised().filter(t => !isOn(t));
// applique toutes les recommandées après confirmation ; renvoie true si lancé
async function applyRecommended(btn) {
  const list = pending(); if (!list.length) return false;
  const n = list.length;
  if (!await confirmBox(`Appliquer ${n} ${plural(n, 'optimisation recommandée', 'optimisations recommandées')} ?`,
    settings.rp ? 'Un point de restauration Windows est créé avant. Chaque réglage reste annulable.' : 'Chaque réglage reste annulable.', 'Appliquer', false, list.map(t => t.Name))) return false;
  const label = btn.innerHTML; btn.disabled = true; btn.textContent = 'Application en cours...';
  try { const r = await applyTweaks(list.map(t => t.Id), true); toast('Optimisations appliquées', `${r.ok} ${plural(r.ok, 'réglage modifié', 'réglages modifiés')}.`); }
  catch (e) { toast('Application interrompue', e.message, 'err'); }
  btn.innerHTML = label; btn.disabled = !pending().length;
  return true;
}

/* ============================================================ ACCUEIL */
const ringSvg = (r = 78, id = '') => { const len = 2 * Math.PI * r; return `<svg viewBox="0 0 176 176"><circle class="bgc" cx="88" cy="88" r="${r}"/><circle class="fgc" ${id ? `id="${id}"` : ''} cx="88" cy="88" r="${r}" stroke-dasharray="${len}" stroke-dashoffset="${len}"/></svg>`; };
const RING = 2 * Math.PI * 78;
function renderHome(page) {
  const user = S.init?.User || '';
  setHead(user ? `Bonjour ${user}` : 'Accueil', 'Voici l\'état de ton PC en temps réel.');
  page.innerHTML = `
    <div class="home">
      <section class="glass score">
        <h2 class="h">Niveau d'optimisation</h2>
        <div class="ring">${ringSvg(78, 'ringFg')}<div class="val"><b><span id="scoreVal" style="all:unset">0</span><small>%</small></b><span id="scoreSub">analyse...</span></div></div>
        <p id="scoreTxt">Lecture des réglages de Windows, quelques secondes.</p>
        <button class="cta" id="optNow" disabled>${icon('zap')} Optimiser maintenant</button>
      </section>
      <section class="glass live">
        <h2 class="h">Activité en direct</h2>
        <div class="reads">${[['cpu', 'Processeur'], ['gpu', 'Carte graphique'], ['ram', 'Mémoire']].map(([k, l]) => `
          <div class="read"><span class="k"><i style="background:${COLORS[k]}"></i>${l}</span><span class="n"><span id="g_${k}">0</span><small>%</small></span><span class="d" id="gs_${k}"></span></div>`).join('')}</div>
        <div class="plot"><canvas id="liveC" tabindex="0" role="img" aria-label="Charge du processeur, de la carte graphique et de la mémoire sur les deux dernières minutes"></canvas></div>
      </section>
      <section class="glass pad pc"><h2 class="h">Mon PC</h2><dl class="specs" id="sys"><div class="muted">Lecture des composants...</div></dl></section>
    </div>`;
  reveal($('.home', page));
  S.liveHover = hoverPlot($('#liveC'), liveView, x => drawLive(x), x => {
    const p = S.hist.find(q => q.t === x) || S.hist[S.hist.length - 1], ago = Math.round((S.hist[S.hist.length - 1].t - p.t) / 1000);
    return { title: ago ? `il y a ${ago} s` : 'maintenant', items: [['cpu', 'Processeur'], ['gpu', 'Carte graphique'], ['ram', 'Mémoire']].filter(([k]) => p[k] != null).map(([k, n]) => ({ color: COLORS[k], value: p[k] + ' %', name: n })) };
  });
  cleanup.push(() => { S.liveHover = null; });
  paintLoad(); drawLive();

  (S.sys ? Promise.resolve(S.sys) : bg('sysinfo')).then(rows => {
    S.sys = rows; const el = $('#sys'); if (!el) return;
    el.innerHTML = arr(rows).filter(r => r.k !== 'Démarré depuis').map(r => `<div><dt>${esc(r.k)}</dt><dd>${esc(r.v)}</dd></div>`).join('');
    reveal(el);
  }).catch(e => { const el = $('#sys'); if (el) el.innerHTML = `<div class="muted">${esc(e.message)}</div>`; });

  const paintScore = () => {
    if (!S.tweaks || !$('#scoreVal')) return;
    const tot = advised().length, rec = pending().length, on = tot - rec;
    const pct = rec ? Math.min(99, Math.round(on / Math.max(1, tot) * 100)) : 100; // 100 % seulement si tout est en place
    tweenNum($('#scoreVal'), pct, 1100);
    $('#ringFg').style.strokeDashoffset = String(RING * (1 - pct / 100));
    $('#scoreSub').textContent = `${on} sur ${tot}`;
    $('#scoreTxt').textContent = rec ? `${rec} ${plural(rec, 'optimisation recommandée t\'attend.', 'optimisations recommandées t\'attendent.')}` : 'Tous les réglages recommandés sont en place.';
    const b = $('#optNow'); b.disabled = !rec; b.innerHTML = rec ? icon('zap') + ' Optimiser maintenant' : icon('check') + ' PC optimisé';
    b.onclick = async () => { if (await applyRecommended(b)) paintScore(); };
  };
  if (S.tweaks) requestAnimationFrame(() => requestAnimationFrame(paintScore));
  else loadTweaks().then(paintScore).catch(e => { const t = $('#scoreTxt'); if (t) t.textContent = e.message; });
}
function paintLoad() {
  const L = S.load; if (!L || !$('#g_cpu')) return;
  tweenNum($('#g_cpu'), L.Cpu); tweenNum($('#g_ram'), L.Ram);
  if (L.Gpu == null) $('#g_gpu').textContent = '-'; else tweenNum($('#g_gpu'), L.Gpu);
  $('#gs_cpu').textContent = 'Charge totale'; $('#gs_gpu').textContent = L.Gpu == null ? 'Non disponible' : 'Moteur 3D';
  $('#gs_ram').textContent = `${fr(L.RamUsed)} sur ${fr(L.RamTotal)} Go`;
}
function liveView(end = S.liveEnd) {
  const H = S.hist; if (H.length < 2) return null;
  end = end ?? H[H.length - 1].t;
  const x0 = Math.min(Math.max(H[0].t, end - 120000), end - 4000);
  return { x0, x1: end, xs: H.filter(p => p.t >= x0 && p.t <= end + 1).map(p => p.t) };
}
function drawLive(hover = S.liveHover?.x ?? null, end) {
  const c = $('#liveC'), v = liveView(end); if (!c) return;
  if (!v) { plot(c, { x0: 0, x1: 1, yMax: 100, ticks: [0, 50, 100], fmt: n => n + ' %', xl: '', xr: 'maintenant', series: [] }); return; }
  const H = S.hist, at = k => { // valeur interpolée au bord droit, pour que la pastille suive la courbe
    for (let i = H.length - 1; i > 0; i--) if (H[i - 1].t <= v.x1) { const a = H[i - 1], b = H[i]; if (a[k] == null || b[k] == null) return null; return a[k] + (b[k] - a[k]) * Math.min(1, (v.x1 - a.t) / (b.t - a.t)); }
    return H[0][k];
  };
  const sec = Math.round((v.x1 - v.x0) / 1000);
  plot(c, {
    x0: v.x0, x1: v.x1, yMax: 100, ticks: [0, 50, 100], fmt: n => n + ' %', xl: sec >= 118 ? 'il y a 2 min' : `il y a ${sec} s`, xr: 'maintenant', hover,
    series: ['ram', 'gpu', 'cpu'].map(k => ({ color: COLORS[k], pts: H.filter(p => p[k] != null).map(p => [p.t, p[k]]), end: at(k) }))
  });
}
let liveRaf = 0;
function slideLive() {
  const H = S.hist; if (H.length < 2) return;
  const to = H[H.length - 1].t, from = S.liveEnd ?? H[H.length - 2].t;
  cancelAnimationFrame(liveRaf);
  if (!$('#liveC') || calm.matches || document.body.classList.contains('idle')) { S.liveEnd = to; drawLive(); return; }
  const t0 = performance.now();
  const step = now => {
    const p = Math.min(1, (now - t0) / 700), e = 1 - Math.pow(1 - p, 3);
    S.liveEnd = from + (to - from) * e; drawLive();
    if (p < 1) liveRaf = requestAnimationFrame(step); else S.liveEnd = to;
  };
  liveRaf = requestAnimationFrame(step);
}

/* ============================================================ OPTIMISATIONS */
const CATS = ['Toutes', 'Performance', 'Jeu', 'Réseau', 'Confidentialité', 'Windows'];
function renderBoost(page) {
  setHead('Optimisations', 'Chaque réglage garde en mémoire la valeur d\'origine et s\'annule en un clic.',
    `<div class="search">${icon('search')}<input type="text" id="tsearch" placeholder="Rechercher un réglage" aria-label="Rechercher un réglage" value="${esc(S.search)}"></div>
     <button class="btn" id="tre">${icon('refresh')} Réanalyser</button>`);
  const tabs = () => setTabs(CATS.map(c => {
    const l = (S.tweaks || []).filter(t => c === 'Toutes' || t.Cat === c);
    return { id: c, label: c, count: S.tweaks ? `${l.filter(isOn).length}/${l.length}` : null };
  }), S.tab, c => { S.tab = c; tabs(); grid(true); $('#scroller').scrollTop = 0; });
  tabs();
  page.innerHTML = `<div id="tgrid"><div class="loading">Analyse des réglages de Windows...</div></div>
    <div class="dock"><div class="info" id="recInfo">Analyse en cours...</div><span class="spacer"></span><button class="cta" id="recApply" disabled>${icon('zap')} Appliquer les recommandées</button></div>`;

  const WHEN = { 'Redémarrage': 'Actif après redémarrage', 'Déconnexion': 'Actif après reconnexion' };
  const locked = t => t.Wait || t.Na || (t.Active && !t.Mine);
  const note = t => t.Wait ? 'Lecture en cours...' : t.Na ? 'Ne concerne pas ce PC' : t.Active && !t.Mine ? 'Déjà actif dans Windows' : t.Mine && !t.Active ? 'Appliqué en partie' : (WHEN[t.Reboot] || '');
  const row = t => `
    <div class="li" data-id="${esc(t.Id)}">
      <div class="grow"><h3>${esc(t.Name)}${t.Rec ? '<span class="rec">Recommandé</span>' : ''}</h3><p>${esc(t.Desc)}</p></div>
      <span class="side-note">${esc(note(t))}</span>
      <button class="switch ${isOn(t) ? 'on' : ''}" role="switch" aria-checked="${isOn(t)}" aria-label="${esc(t.Name)}" ${locked(t) ? 'disabled' : ''}></button>
    </div>`;
  const grid = (anim = false) => {
    const g = $('#tgrid'); if (!g || !S.tweaks) return;
    const q = S.search.trim().toLowerCase();
    const list = S.tweaks.filter(t => (S.tab === 'Toutes' || t.Cat === S.tab) && (!q || (t.Name + ' ' + t.Desc).toLowerCase().includes(q)));
    if (!list.length) { g.innerHTML = `<div class="glass empty">Aucun réglage ne correspond à « ${esc(S.search)} ».</div>`; return; }
    const cats = S.tab === 'Toutes' ? CATS.slice(1) : [S.tab];
    g.innerHTML = cats.map(c => {
      const l = list.filter(t => t.Cat === c); if (!l.length) return '';
      return (S.tab === 'Toutes' ? `<h2 class="group-h">${esc(c)}<span>${l.length} ${plural(l.length, 'réglage', 'réglages')}</span></h2>` : '') + `<section class="glass list">${l.map(row).join('')}</section>`;
    }).join('');
    if (anim) { reveal(g); if (S.tab !== 'Toutes') reveal($('.list', g)); }
    $$('.switch', g).forEach(sw => sw.onclick = () => toggle(sw));
  };
  // met à jour les lignes sur place : l'interrupteur glisse au lieu d'être redessiné
  const sync = () => {
    $$('#tgrid .li').forEach(li => {
      const t = S.tweaks.find(x => x.Id === li.dataset.id), sw = $('.switch', li); if (!t) return;
      sw.classList.toggle('on', isOn(t)); sw.setAttribute('aria-checked', isOn(t)); sw.disabled = locked(t);
      $('.side-note', li).textContent = note(t);
    });
    tabs(); bar();
  };
  const toggle = async sw => {
    const id = sw.closest('.li').dataset.id, t = S.tweaks.find(x => x.Id === id), on = !isOn(t);
    sw.classList.add('wait');
    try { const r = await applyTweaks([id], on); if (r.ok) toast(on ? 'Réglage activé' : 'Réglage désactivé', t.Name); }
    catch (e) { toast('Modification impossible', e.message, 'err'); }
    sw.classList.remove('wait'); sync();
  };
  const bar = () => {
    if (!S.tweaks || !$('#recInfo')) return;
    const n = pending().length;
    $('#recInfo').innerHTML = n ? `<b>${n}</b> ${plural(n, 'optimisation recommandée à appliquer', 'optimisations recommandées à appliquer')}` : 'Toutes les optimisations recommandées sont actives';
    $('#recApply').disabled = !n;
  };
  $('#tsearch').oninput = e => { S.search = e.target.value; grid(); };
  $('#recApply').onclick = async e => { if (await applyRecommended(e.currentTarget)) sync(); };
  $('#tre').onclick = async e => {
    const b = e.currentTarget; b.disabled = true; b.classList.add('spin');
    await loadTweaks(true).then(() => toast('Analyse terminée')).catch(er => toast('Analyse impossible', er.message, 'err'));
    b.disabled = false; b.classList.remove('spin'); if (S.tweaks && $('#tgrid')) { grid(); sync(); late(); }
  };
  // les fonctionnalités Windows sont longues à lire : leur ligne se complète après les autres
  const late = () => {
    if (!S.tweaks?.some(t => t.Wait)) return;
    bg('features').then(r => {
      const t = S.tweaks?.find(x => x.Id === r?.Id); if (t?.Wait) Object.assign(t, r, { Wait: false });
      if (current.id === 'boost' && $('#tgrid .li')) sync();
    }).catch(() => { });
  };
  const done = () => { if (current.id !== 'boost') return; grid(true); tabs(); bar(); late(); };
  if (S.tweaks) done(); else loadTweaks().then(done).catch(e => { const g = $('#tgrid'); if (g) g.innerHTML = `<div class="glass empty">${esc(e.message)}</div>`; });
}

/* ============================================================ CHECK-UP */
function renderCheckup(page) {
  setHead('Check-up', 'À lancer de temps en temps pour garder un système propre et réactif.');
  page.innerHTML = `
    <div id="cgrid"><div class="loading">Chargement...</div></div>
    <div class="dock">
      <div class="info" id="selInfo"></div>
      <div class="row" style="gap:16px"><span class="muted">Sélection :</span><button class="link" id="selRec">Recommandés</button><button class="link" id="selAll">Tout</button><button class="link" id="selNone">Aucun</button></div>
      <span class="spacer"></span><button class="cta" id="runCheck">${icon('checkup')} Lancer le check-up</button><i class="bar" id="runBar"></i>
    </div>`;
  const done = new Map();
  const saveSel = () => store.set('checkupSel', [...S.sel]);
  const info = () => {
    const n = S.sel.size, el = $('#selInfo'); if (!el) return;
    let total = 0; if (S.sizes) S.sel.forEach(id => total += Number(S.sizes[id] || 0));
    if (!S.checkupRunning) el.innerHTML = n ? `<b>${n}</b> ${plural(n, 'élément sélectionné', 'éléments sélectionnés')}${total ? `, environ <b>${fmtSize(total)}</b> à libérer` : ''}` : 'Aucun élément sélectionné';
    $('#runCheck').disabled = !n || S.checkupRunning;
    document.body.classList.toggle('running', S.checkupRunning);
  };
  const foot = c => done.get(c.Id) || (c.Kind === 'clean' ? (S.sizes ? (Number(S.sizes[c.Id]) > 0 ? `<b>${fmtSize(S.sizes[c.Id])}</b> à libérer` : 'Rien à nettoyer') : 'Calcul de la taille...') : c.Kind === 'long' ? 'Plusieurs minutes' : 'Instantané');
  const setFoot = (id, html) => { const f = $('#f_' + id); if (f) f.innerHTML = html; };
  const grid = () => {
    const g = $('#cgrid'); if (!g || !S.checkup) return;
    g.className = 'tiles';
    g.innerHTML = S.checkup.map(c => `
      <button class="glass tile" role="checkbox" data-id="${esc(c.Id)}">
        <span class="top"><h3>${esc(c.Name)}</h3><span class="box">${icon('check')}</span></span>
        <p>${esc(c.Desc)}</p><span class="foot" id="f_${esc(c.Id)}">${foot(c)}</span>
      </button>`).join('');
    reveal(g);
    $$('.tile', g).forEach(t => t.onclick = () => {
      if (S.checkupRunning) return;
      const id = t.dataset.id; S.sel.has(id) ? S.sel.delete(id) : S.sel.add(id); saveSel(); marks();
    });
    marks();
  };
  const marks = () => { $$('.tile').forEach(t => { const on = S.sel.has(t.dataset.id); t.classList.toggle('sel', on); t.setAttribute('aria-checked', on); }); info(); };
  const pick = f => { if (S.checkupRunning || !S.checkup) return; S.sel = new Set(S.checkup.filter(f).map(c => c.Id)); saveSel(); marks(); };
  $('#selRec').onclick = () => pick(c => c.Default);
  $('#selAll').onclick = () => pick(c => c.Kind !== 'long');
  $('#selNone').onclick = () => pick(() => false);

  $('#runCheck').onclick = async () => {
    const items = S.checkup.filter(c => S.sel.has(c.Id));
    if (items.some(c => c.Kind === 'long') && !await confirmBox('Lancer les tâches longues ?', 'La réparation système et l\'optimisation des disques peuvent prendre plusieurs minutes. Tu peux continuer à utiliser ton PC pendant ce temps.', 'Lancer')) return;
    S.checkupRunning = true; info(); done.clear();
    const bar = p => { const b = $('#runBar'); if (b) { b.style.opacity = 1; b.style.transform = `scaleX(${p})`; } };
    let freed = 0, errors = 0, i = 0;
    bar(.02);
    for (const c of items) {
      const tile = $(`.tile[data-id="${c.Id}"]`); tile?.classList.add('busy'); setFoot(c.Id, 'En cours...');
      if ($('#selInfo')) $('#selInfo').innerHTML = `<b>${i + 1} sur ${items.length}</b>, ${esc(c.Name)}`;
      try {
        const r = await api('checkup/run', { id: c.Id });
        if (r.Started) {
          let st;
          do { await sleep(2000); st = await api('checkup/status', { id: c.Id }); if (st.Message) setFoot(c.Id, esc(st.Message.slice(-110))); } while (st.Running);
          done.set(c.Id, `<span class="ok">${icon('check')} Terminé</span>`);
        } else {
          freed += Number(r.Freed || 0);
          done.set(c.Id, `<span class="ok">${icon('check')} ${esc(r.Message)}</span>`);
          if (S.sizes && r.Left != null) S.sizes[c.Id] = r.Left;
        }
      } catch (e) { errors++; done.set(c.Id, `<span class="ko">${esc(e.message)}</span>`); }
      setFoot(c.Id, done.get(c.Id)); tile?.classList.remove('busy'); bar(++i / items.length);
    }
    S.checkupRunning = false; info();
    setTimeout(() => { const b = $('#runBar'); if (b) b.style.opacity = 0; }, 900);
    toast('Check-up terminé', (freed ? `${fmtSize(freed)} libérés. ` : '') + (errors ? `${errors} ${plural(errors, 'élément a échoué', 'éléments ont échoué')}.` : ''), errors ? 'warn' : 'ok');
  };

  (async () => {
    if (!S.checkup) S.checkup = arr(await api('checkup'));
    if (!S.selInit) { S.sel = new Set(S.checkup.filter(c => c.Default).map(c => c.Id)); S.selInit = true; saveSel(); }
    S.sel = new Set([...S.sel].filter(id => S.checkup.some(c => c.Id === id)));
    if (current.id !== 'checkup') return;
    grid();
    bg('sizes').then(s => { S.sizes = s; if (!S.checkup || !$('#cgrid')) return; S.checkup.forEach(c => { if (!$(`.tile.busy[data-id="${c.Id}"]`)) setFoot(c.Id, foot(c)); }); info(); }).catch(() => { });
  })().catch(e => { const g = $('#cgrid'); if (g) g.innerHTML = `<div class="glass empty">${esc(e.message)}</div>`; });
}

/* ============================================================ JEUX */
async function gameIcon(g) {
  if (g._icon === undefined) {
    g._icon = null;
    try { const r = await fetch(`/api/icon?id=${g.Id}&t=${TOKEN}`); if (r.ok) g._icon = URL.createObjectURL(await r.blob()); } catch { }
  }
  return g._icon;
}
function renderGames(page) {
  const tabs = () => setTabs([
    { id: 'lib', label: 'Bibliothèque', count: S.games ? S.games.length : null },
    { id: 'prof', label: 'Profils de jeu', count: S.profiles ? S.profiles.length : null }
  ], S.gamesTab, t => { S.gamesTab = t; tabs(); body(); });
  tabs();
  page.innerHTML = '<div id="gbody"></div>';

  const body = () => {
    const b = $('#gbody'); if (!b) return;
    if (S.gamesTab === 'prof') return profilesView(b);
    setHead('Jeux', 'Jeux trouvés sur Steam, Epic, GOG, Ubisoft, Riot, Battle.net et EA.', `<button class="btn" id="gscan">${icon('refresh')} Actualiser</button>`);
    $('#gscan').onclick = () => { S.games = null; body(); };
    if (!S.games) {
      b.innerHTML = '<div class="loading">Recherche des jeux installés...</div>';
      api('games').then(g => { S.games = arr(g); if (current.id !== 'games') return; tabs(); if (S.gamesTab === 'lib') body(); }).catch(e => b.innerHTML = `<div class="glass empty">${esc(e.message)}</div>`);
      return;
    }
    if (!S.games.length) { b.innerHTML = '<div class="glass empty">Aucun jeu trouvé. Installe un jeu puis actualise la liste.</div>'; return; }
    b.innerHTML = `<div class="posters">${S.games.map(g => `
      <article class="poster" data-id="${g.Id}">
        ${g.HasArt ? `<img class="art" src="/api/art?id=${g.Id}&t=${TOKEN}" alt="">` : `<div class="mark"><div class="ini">${esc(initials(g.Name))}</div></div>`}
        <div class="cap"><b title="${esc(g.Name)}">${esc(g.Name)}</b><span>${esc(g.Launcher)}</span>
          <div class="acts"><div>
            <button class="cta" data-a="launch" ${g.CanLaunch ? '' : 'disabled title="À lancer depuis son launcher"'}>${icon('play')} Jouer</button>
            <button class="btn" data-a="profile" title="Profil de jeu" aria-label="Profil de jeu">${icon('sliders')}</button>
            <button class="btn" data-a="folder" title="Ouvrir le dossier" aria-label="Ouvrir le dossier">${icon('folder')}</button>
          </div></div></div>
      </article>`).join('')}</div>`;
    reveal($('.posters', b));
    // sans jaquette : l'icône du jeu, et sa version floutée en fond
    S.games.filter(g => !g.HasArt).forEach(async g => {
      const src = await gameIcon(g), p = $(`.poster[data-id="${g.Id}"]`); if (!src || !p) return;
      p.insertAdjacentHTML('afterbegin', `<img class="halo" src="${src}" alt="">`); $('.mark', p).innerHTML = `<img src="${src}" alt="">`;
    });
    $$('.poster [data-a]', b).forEach(btn => btn.onclick = async () => {
      const g = S.games.find(x => x.Id == btn.closest('.poster').dataset.id), a = btn.dataset.a;
      try {
        if (a === 'launch') { await api('games/launch', { id: g.Id }); toast('Lancement', g.Name); }
        if (a === 'folder') await api('games/folder', { id: g.Id });
        if (a === 'profile') { const r = await api('games/exe', { id: g.Id }); profileModal(r.Exe || '', g.Name); }
      } catch (err) { toast('Action impossible', err.message, 'err'); }
    });
  };

  const profilesView = b => {
    setHead('Jeux', 'Réglages que Windows applique à chaque lancement du jeu.', `<button class="cta" id="padd">${icon('plus')} Nouveau profil</button>`);
    $('#padd').onclick = () => profileModal('', '');
    b.innerHTML = '<div class="loading">Chargement...</div>';
    api('profiles').then(p => {
      S.profiles = arr(p); if (current.id !== 'games' || S.gamesTab !== 'prof') return; tabs();
      if (!S.profiles.length) { b.innerHTML = '<div class="glass empty">Aucun profil pour l\'instant. Crée-en un ici, ou depuis un jeu de la bibliothèque.</div>'; return; }
      b.innerHTML = `<section class="glass list">${S.profiles.map((p, i) => `<div class="li">
        <div class="avatar">${esc(initials(p.Exe.replace(/\.exe$/i, '')))}</div>
        <div class="grow"><h3>${esc(p.Exe)}</h3><span class="path" title="${esc(p.Path)}">${esc(p.Path)}</span></div>
        <span class="side-note">${esc([p.Cpu && 'CPU prioritaire', p.Gpu && 'GPU performant', p.Dscp && 'Réseau prioritaire'].filter(Boolean).join(', '))}</span>
        <button class="btn danger" data-i="${i}">Retirer</button></div>`).join('')}</section>`;
      reveal($('.list', b));
      $$('[data-i]', b).forEach(btn => btn.onclick = async () => {
        try { S.profiles = arr(await api('profiles/remove', { path: S.profiles[btn.dataset.i].Path })); toast('Profil retiré'); profilesView(b); tabs(); } catch (e) { toast('Suppression impossible', e.message, 'err'); }
      });
    }).catch(e => b.innerHTML = `<div class="glass empty">${esc(e.message)}</div>`);
  };

  const profileModal = (exe, name) => modal(`
    <h2 id="modalTitle">Profil de jeu${name ? ' : ' + esc(name) : ''}</h2>
    <p>Windows applique ces réglages à chaque lancement de cet exécutable.</p>
    <div class="field"><label for="pexe">Exécutable du jeu (.exe)</label><input type="text" id="pexe" value="${esc(exe)}" placeholder="C:\\Jeux\\MonJeu\\jeu.exe"></div>
    <label class="chk"><input type="checkbox" id="pcpu" checked> Priorité haute sur le processeur</label>
    <label class="chk"><input type="checkbox" id="pgpu" checked> Utiliser la carte graphique la plus performante</label>
    <label class="chk"><input type="checkbox" id="pdscp"> Priorité réseau (marquage QoS DSCP 46)</label>
    <div class="actions"><button class="btn" data-close="cancel">Annuler</button><button class="cta" id="psave">Enregistrer</button></div>`,
    (box, close) => {
      $('#psave', box).onclick = async () => {
        const path = $('#pexe', box).value;
        try {
          S.profiles = arr(await api('profiles/set', { path, cpu: $('#pcpu', box).checked, gpu: $('#pgpu', box).checked, dscp: $('#pdscp', box).checked }));
          toast('Profil enregistré', path.split('\\').pop()); close(true); tabs(); if (S.gamesTab === 'prof') body();
        } catch (e) { toast('Enregistrement impossible', e.message, 'err'); }
      };
    });
  body();
}

/* ============================================================ MATÉRIEL */
function renderHardware(page) {
  setHead('Matériel', 'Composants de ton PC, lus directement dans Windows.');
  page.innerHTML = '<div class="loading">Lecture des composants...</div>';
  bg('hardware').then(secs => {
    if (current.id !== 'hardware') return;
    page.innerHTML = '<div class="hw">' + arr(secs).map(s => `
      <section class="glass"><h3>${icon(s.Icon)} ${esc(s.Title)}</h3><dl>${arr(s.Rows).map(r => `<dt>${esc(r.k)}</dt><dd>${esc(r.v)}</dd>`).join('')}</dl></section>`).join('') + '</div>';
    reveal($('.hw', page));
  }).catch(e => page.innerHTML = `<div class="glass empty">${esc(e.message)}</div>`);
}

/* ============================================================ SANTÉ */
const HEALTH = { ok: ['check', 'Bon'], info: ['info', 'À savoir'], warn: ['alert', 'À surveiller'], bad: ['alert', 'À régler'] };
function renderHealth(page) {
  setHead('Santé du PC', 'Ce que Windows a relevé sur les 30 derniers jours. Cette page lit, elle ne modifie rien.', `<button class="btn" id="hre">${icon('refresh')} Réanalyser</button>`);
  const paint = () => {
    const list = arr(S.health.Checks), n = k => list.filter(c => c.State === k).length, bad = n('bad'), warn = n('warn');
    const st = bad ? 'bad' : warn ? 'warn' : 'ok', todo = bad + warn;
    const order = { bad: 0, warn: 1, info: 2, ok: 3 };
    page.innerHTML = `
      <section class="glass verdict s-${st}"><span class="st">${icon(st === 'ok' ? 'check' : 'alert')}</span>
        <div class="grow"><h2>${st === 'ok' ? 'Ton PC est en bonne santé' : bad ? `${bad} ${plural(bad, 'problème à régler', 'problèmes à régler')}` : `${warn} ${plural(warn, 'point à surveiller', 'points à surveiller')}`}</h2>
        <p>${todo ? `Rien à faire pour les ${list.length - todo} autres points vérifiés.` : `Les ${list.length} points vérifiés ne demandent rien.`} Analyse de ${esc(S.health.At)}.</p></div></section>
      <section class="glass list">${[...list].sort((a, b) => order[a.State] - order[b.State]).map(c => {
        const more = c.Advice || arr(c.Rows).length, open = c.State === 'bad' || c.State === 'warn';
        return `<article class="hc s-${c.State} ${open ? 'open' : ''}"><button class="hc-top" ${more ? `aria-expanded="${open}"` : 'disabled'}>
          <span class="avatar">${icon(c.Icon)}</span><span class="grow"><b>${esc(c.Title)}</b><span>${esc(c.Summary)}</span></span>
          <span class="state">${icon(HEALTH[c.State][0])}${HEALTH[c.State][1]}</span>${more ? icon('down', 'class="chev"') : '<i class="chev"></i>'}</button>
          ${more ? `<div class="hc-more"><div><div class="hc-in">${c.Advice ? `<p>${esc(c.Advice)}</p>` : ''}
            ${arr(c.Rows).length ? `<dl>${arr(c.Rows).map(r => `<dt>${esc(r.k)}</dt><dd>${esc(r.v)}</dd>`).join('')}</dl>` : ''}
            ${c.Tool && c.State !== 'ok' ? `<button class="btn" data-tool="${esc(c.Tool)}">${esc(c.ToolLabel)}</button>` : ''}</div></div></div>` : ''}</article>`;
      }).join('')}</section>`;
    reveal(page);
    $$('.hc-top[aria-expanded]', page).forEach(b => b.onclick = () => { const on = b.parentElement.classList.toggle('open'); b.setAttribute('aria-expanded', on); });
    $$('[data-tool]', page).forEach(b => b.onclick = () => b.dataset.tool.startsWith('page:') ? go(b.dataset.tool.slice(5)) : api('open/tool', { tool: b.dataset.tool }).catch(e => toast('Ouverture impossible', e.message, 'err')));
  };
  const load = refresh => {
    if (!S.health || refresh) page.innerHTML = '<div class="loading">Lecture des journaux de Windows...</div>';
    const b = $('#hre'); b.disabled = true; b.classList.add('spin');
    bg('health', refresh).then(h => { S.health = h; updateBadges(); if (current.id === 'health') paint(); })
      .catch(e => { if (current.id === 'health') page.innerHTML = `<div class="glass empty">${esc(e.message)}</div>`; })
      .finally(() => { b.disabled = false; b.classList.remove('spin'); });
  };
  $('#hre').onclick = () => load(true);
  if (S.health) paint(); else load(false);
}

/* ============================================================ APPLICATIONS */
function renderApps(page) {
  S.appSel = new Set();
  setHead('Applications', 'Retire ce dont tu ne te sers pas. Rien n\'est sélectionné d\'avance.',
    `<div class="search">${icon('search')}<input type="text" id="asearch" placeholder="Rechercher une application" aria-label="Rechercher une application" value="${esc(S.appSearch)}"></div>
     <button class="btn" id="are">${icon('refresh')} Actualiser</button>`);
  const TABS = [['sug', 'Suggestions', a => a.Why], ['store', 'Applis Windows', a => a.Kind === 'store'], ['program', 'Programmes', a => a.Kind === 'program']];
  const of = id => (S.apps || []).filter(TABS.find(t => t[0] === id)[2]);
  const tabs = () => setTabs(TABS.map(([id, label]) => ({ id, label, count: S.apps ? of(id).length : null })), S.appTab, t => { S.appTab = t; tabs(); grid(true); $('#scroller').scrollTop = 0; });
  page.innerHTML = `<div id="agrid"><div class="loading">Lecture des applications installées...</div></div>
    <div class="dock" id="adock"><div class="info" id="ainfo"></div><button class="link" id="anone">Tout désélectionner</button><span class="spacer"></span><button class="cta danger" id="arun">${icon('trash')} Désinstaller la sélection</button></div>`;
  const HINT = { sug: 'Souvent préinstallées et rarement utiles. À toi de voir : si tu t\'en sers, garde-les.', store: 'Installées pour ton compte Windows. Tu peux les retrouver dans le Microsoft Store.', program: 'Chaque programme ouvre son propre désinstallateur.' };
  const row = a => {
    const store = a.Kind === 'store', sel = S.appSel.has(a.Id), note = [a.Size ? fmtSize(a.Size) : '', a.Date ? `installé le ${a.Date}` : ''].filter(Boolean).join(', ');
    return `<div class="li app ${store ? 'pick' : ''} ${sel ? 'sel' : ''}" data-id="${esc(a.Id)}" ${store ? `role="checkbox" tabindex="0" aria-checked="${sel}"` : ''}>
      ${store ? `<span class="box">${icon('check')}</span>` : S.appTab === 'sug' ? '<span class="box none"></span>' : ''}
      <span class="avatar ic">${esc(initials(a.Name))}${a.HasIcon ? `<img src="/api/appicon?n=${a.N}&t=${TOKEN}" alt="" loading="lazy">` : ''}</span>
      <div class="grow"><h3>${esc(a.Name)}${a.Why && S.appTab === 'sug' ? `<span class="why">${esc(a.Why)}</span>` : ''}</h3><span class="path">${esc(a.Publisher || 'Éditeur inconnu')}</span></div>
      <span class="side-note">${esc(note)}</span>${store ? '' : '<button class="btn danger" data-rm>Désinstaller</button>'}</div>`;
  };
  const grid = (anim = false) => {
    const g = $('#agrid'); if (!g || !S.apps) return;
    const q = S.appSearch.trim().toLowerCase(), list = of(S.appTab).filter(a => !q || (a.Name + ' ' + a.Publisher).toLowerCase().includes(q));
    g.innerHTML = `<p class="tab-hint">${HINT[S.appTab]}</p>` + (list.length ? `<section class="glass list">${list.map(row).join('')}</section>`
      : `<div class="glass empty">${q ? `Aucune application ne correspond à « ${esc(S.appSearch)} ».` : 'Rien à suggérer : ton PC est déjà propre.'}</div>`)
      + (S.appTab !== 'sug' && !q ? `<p class="tab-hint end">${S.appHidden} composants de Windows, pilotes et bibliothèques sont masqués pour éviter de casser quelque chose.</p>` : '');
    if (anim) reveal($('.list', g));
    $$('.avatar img', g).forEach(i => { i.onload = () => i.parentElement.classList.add('has'); i.onerror = () => i.remove(); });
    $$('.app.pick', g).forEach(li => {
      const flip = () => { if (S.appBusy) return; const id = li.dataset.id; S.appSel.has(id) ? S.appSel.delete(id) : S.appSel.add(id); const on = S.appSel.has(id); li.classList.toggle('sel', on); li.setAttribute('aria-checked', on); dock(); };
      li.onclick = flip; li.onkeydown = e => { if (e.key === ' ' || e.key === 'Enter') { e.preventDefault(); flip(); } };
    });
    $$('[data-rm]', g).forEach(b => b.onclick = () => program(b.closest('.app').dataset.id));
    dock();
  };
  const dock = () => {
    const n = S.appSel.size, d = $('#adock'); if (!d) return;
    d.classList.toggle('away', !n && !S.appBusy);
    if (!S.appBusy) $('#ainfo').innerHTML = `<b>${n}</b> ${plural(n, 'application sélectionnée', 'applications sélectionnées')}`;
    $('#arun').disabled = !n || S.appBusy; $('#anone').hidden = S.appBusy;
  };
  const gone = async id => {
    const li = $(`.app[data-id="${CSS.escape(id)}"]`);
    S.apps = S.apps.filter(a => a.Id !== id); S.appSel.delete(id);
    if (li) { li.style.height = li.offsetHeight + 'px'; void li.offsetHeight; li.classList.add('bye'); await sleep(320); li.remove(); }
    if (current.id === 'apps') { tabs(); dock(); if (!$('.app')) grid(); }
  };
  $('#anone').onclick = () => { S.appSel.clear(); grid(); };
  $('#arun').onclick = async () => {
    const list = S.apps.filter(a => S.appSel.has(a.Id)), n = list.length;
    if (!await confirmBox(`Désinstaller ${n} ${plural(n, 'application', 'applications')} ?`, 'Elles sont retirées de ton compte Windows avec leurs données. Pour revenir en arrière, il faudra les réinstaller depuis le Microsoft Store.', 'Désinstaller', true, list.map(a => a.Name))) return;
    S.appBusy = true; dock(); let ok = 0, i = 0;
    for (const a of list) {
      const li = $(`.app[data-id="${CSS.escape(a.Id)}"]`); li?.classList.add('busy');
      if ($('#ainfo')) $('#ainfo').innerHTML = `<b>${++i} sur ${n}</b>, ${esc(a.Name)}`;
      try { await api('apps/remove', { id: a.Id }); ok++; await gone(a.Id); } catch (e) { li?.classList.remove('busy'); toast(`${a.Name} n'a pas été retirée`, e.message, 'err', 8000); }
    }
    S.appBusy = false; dock(); if (ok) toast('Désinstallation terminée', `${ok} ${plural(ok, 'application retirée', 'applications retirées')}.`);
  };
  const program = async id => {
    const a = S.apps.find(x => x.Id === id);
    if (!await confirmBox(`Désinstaller ${a.Name} ?`, 'Son désinstallateur va s\'ouvrir : suis ses étapes. La liste se mettra à jour toute seule.', 'Continuer', true)) return;
    const li = () => $(`.app[data-id="${CSS.escape(id)}"]`), btn = () => li() && $('[data-rm]', li());
    try {
      await api('apps/remove', { id }); if (btn()) { btn().disabled = true; btn().textContent = 'En cours...'; }
      for (let k = 0; k < 200; k++) {
        await sleep(3000); if (current.id !== 'apps') return;
        if (!(await api('apps/present', { id })).Present) { await gone(id); toast('Programme désinstallé', a.Name); return; }
        if (k === 20 && btn()) { btn().disabled = false; btn().textContent = 'Désinstaller'; }
      }
    } catch (e) { toast('Désinstallation impossible', e.message, 'err', 8000); if (btn()) { btn().disabled = false; btn().textContent = 'Désinstaller'; } }
  };
  const load = () => bg('apps').then(r => { S.apps = arr(r.Apps); S.appHidden = r.Hidden; if (current.id !== 'apps') return; if (!of('sug').length && S.appTab === 'sug') S.appTab = 'store'; tabs(); grid(true); })
    .catch(e => { const g = $('#agrid'); if (g) g.innerHTML = `<div class="glass empty">${esc(e.message)}</div>`; });
  $('#asearch').oninput = e => { S.appSearch = e.target.value; grid(); };
  $('#are').onclick = async e => { const b = e.currentTarget; b.disabled = true; b.classList.add('spin'); S.appSel.clear(); await load(); b.disabled = false; b.classList.remove('spin'); };
  tabs(); dock(); load();
}

/* ============================================================ STOCKAGE */
function renderStorage(page) {
  setHead('Stockage', 'Ce qui prend de la place sur ton PC. GameTune te montre où regarder, mais ne supprime rien ici.', '<span id="sact"></span>');
  let alive = true; cleanup.push(() => { alive = false; });
  const st = () => S.storage.Scan, ready = () => st().Ready && st().Drive === S.stDrive, running = () => st().Running && st().Drive === S.stDrive;
  const tabs = () => setTabs([{ id: 'dirs', label: 'Dossiers' }, { id: 'files', label: 'Gros fichiers' }, { id: 'games', label: 'Jeux' }], S.stTab, t => { S.stTab = t; tabs(); body(); });
  const drives = () => {
    const D = arr(S.storage.Drives);
    $('#sdrives').innerHTML = D.map(d => {
      const used = d.Size - d.Free, p = used / d.Size * 100;
      return `<button class="glass drive ${d.Letter === S.stDrive ? 'on' : ''}" data-d="${esc(d.Letter)}" ${D.length > 1 ? `aria-pressed="${d.Letter === S.stDrive}"` : 'disabled'}>
        <span class="avatar">${icon('disk')}</span><span class="grow"><b>${esc(d.Label || 'Disque')} (${esc(d.Letter)}:)</b><span>${fmtSize(d.Free)} libres sur ${fmtSize(d.Size)}</span>
        <span class="meter ${p > 95 ? 'bad' : p > 88 ? 'warn' : ''}"><i style="width:${p}%"></i></span></span><span class="pct">${Math.round(p)} %</span></button>`;
    }).join('');
    $$('.drive', page).forEach(b => b.onclick = () => { if (S.stDrive === b.dataset.d) return; S.stDrive = b.dataset.d; S.stPath = []; drives(); body(); });
  };
  const act = () => {
    const a = $('#sact'); if (!a) return;
    a.innerHTML = S.stTab === 'games' ? '' : running() ? '<button class="btn" id="sstop">Arrêter</button>' : ready() ? `<button class="btn" id="sgo">${icon('refresh')} Réanalyser</button>` : '';
    $('#sstop')?.addEventListener('click', async () => { S.storage.Scan = await api('storage/cancel'); body(); });
    $('#sgo')?.addEventListener('click', start);
  };
  const start = async () => {
    try { S.stPath = []; S.stFiles = null; S.storage.Scan = await api('storage/scan', { drive: S.stDrive }); body(); } catch (e) { toast('Analyse impossible', e.message, 'err'); }
  };
  let seq = 0;
  const body = async () => {
    const me = ++seq, b = $('#sbody'); if (!b || !alive) return; act();
    if (S.stTab === 'games') return games(me, b);
    if (running()) {
      const d = arr(S.storage.Drives).find(x => x.Letter === S.stDrive), used = d.Size - d.Free;
      b.innerHTML = `<section class="glass scan"><div class="big" id="sbig"></div><p id="sfl"></p><span class="meter"><i id="sbar"></i></span><p class="now" id="snow"></p></section>`;
      while (alive && me === seq && running()) {
        const s = st(); $('#sbig').textContent = fmtSize(s.Bytes); $('#sfl').textContent = `${Number(s.Files).toLocaleString('fr-FR')} fichiers lus`;
        $('#sbar').style.width = Math.min(99, s.Bytes / used * 100) + '%'; $('#snow').textContent = s.Now || '';
        await sleep(500); if (!alive || me !== seq) return;
        try { S.storage.Scan = await api('storage/status'); } catch (e) { toast('Analyse interrompue', e.message, 'err'); return; }
      }
      if (!alive || me !== seq) return; return body();
    }
    if (!ready()) {
      b.innerHTML = `<section class="glass scan"><span class="avatar xl">${icon('disk')}</span><h2 class="h">Analyser le disque ${esc(S.stDrive)}:</h2><p>GameTune mesure la taille de chaque dossier. Compte moins d'une minute, tu peux changer de page pendant ce temps.</p><button class="cta" id="sfirst">${icon('search')} Lancer l'analyse</button></section>`;
      $('#sfirst').onclick = start; return;
    }
    return S.stTab === 'files' ? files(me, b) : dirs(me, b);
  };
  const open = q => api('storage/open', q).catch(e => toast('Ouverture impossible', e.message, 'err'));
  const dirs = async (me, b) => {
    let r; try { r = await api('storage/dir', { path: S.stPath }); } catch (e) { if (S.stPath.length) { S.stPath = []; return body(); } b.innerHTML = `<div class="glass empty">${esc(e.message)}</div>`; return; }
    if (!alive || me !== seq) return;
    const items = arr(r.Items), crumb = [`${S.stDrive}:`, ...S.stPath];
    b.innerHTML = `<div class="crumbs">${crumb.map((c, i) => i === crumb.length - 1 ? `<b>${esc(c)}</b>` : `<button class="link" data-up="${i}">${esc(c)}</button>${icon('right')}`).join('')}<span class="spacer"></span><span class="muted">${fmtSize(r.Size)}, ${Number(r.Files).toLocaleString('fr-FR')} fichiers</span></div>
      <section class="glass list">${items.map((k, i) => { const p = k.Size / Math.max(1, r.Size) * 100; return `
        <div class="li sz ${k.Open ? 'go' : ''}" data-i="${i}" ${k.Open ? 'role="button" tabindex="0"' : ''}><span class="avatar">${icon(k.File ? 'file' : 'folder')}</span>
          <div class="grow"><h3>${esc(k.Name)}</h3><span class="path">${esc(k.Hint || (k.File ? 'Fichier' : `${Number(k.Files).toLocaleString('fr-FR')} ${plural(k.Files, 'fichier', 'fichiers')}`))}</span><span class="meter"><i style="width:${p}%"></i></span></div>
          <span class="num">${fmtSize(k.Size)}<small>${p < 1 ? 'moins de 1' : Math.round(p)} %</small></span>
          <button class="btn icon" data-o="${i}" title="Ouvrir dans l'Explorateur" aria-label="Ouvrir ${esc(k.Name)} dans l'Explorateur">${icon('open')}</button>${k.Open ? icon('right', 'class="chev"') : '<i class="chev"></i>'}</div>`; }).join('')}
        ${r.Rest > 1048576 ? `<div class="li rest"><div class="grow"><span class="path">Le reste : petits fichiers et dossiers</span></div><span class="num">${fmtSize(r.Rest)}</span></div>` : ''}</section>`;
    reveal($('.list', b));
    $$('[data-up]', b).forEach(x => x.onclick = () => { S.stPath = S.stPath.slice(0, +x.dataset.up); body(); });
    $$('.go', b).forEach(li => { const f = () => { S.stPath = [...S.stPath, items[li.dataset.i].Name]; $('#scroller').scrollTop = 0; body(); }; li.onclick = f; li.onkeydown = e => { if (e.target === li && (e.key === 'Enter' || e.key === ' ')) { e.preventDefault(); f(); } }; });
    $$('[data-o]', b).forEach(x => x.onclick = e => { e.stopPropagation(); open({ path: [...S.stPath, items[x.dataset.o].Name] }); });
  };
  const files = async (me, b) => {
    let l; try { l = arr(await api('storage/files')); } catch (e) { b.innerHTML = `<div class="glass empty">${esc(e.message)}</div>`; return; }
    if (!alive || me !== seq) return;
    if (!l.length) { b.innerHTML = '<div class="glass empty">Aucun fichier de plus de 100 Mo.</div>'; return; }
    b.innerHTML = `<p class="tab-hint">Les ${l.length} plus gros fichiers du disque (100 Mo et plus). Vérifie bien à quoi sert un fichier avant de le supprimer toi-même.</p><section class="glass list">${l.map((f, i) => { const c = f.Path.lastIndexOf('\\'); return `
      <div class="li sz"><span class="avatar">${icon('file')}</span><div class="grow"><h3>${esc(f.Path.slice(c + 1))}</h3><span class="path" title="${esc(f.Path)}">${esc(f.Path.slice(0, c))}</span><span class="meter"><i style="width:${f.Size / l[0].Size * 100}%"></i></span></div>
      <span class="num">${fmtSize(f.Size)}<small>${esc(f.Date)}</small></span><button class="btn icon" data-f="${i}" title="Montrer dans l'Explorateur" aria-label="Montrer dans l'Explorateur">${icon('open')}</button></div>`; }).join('')}</section>`;
    reveal($('.list', b)); $$('[data-f]', b).forEach(x => x.onclick = () => open({ file: +x.dataset.f }));
  };
  const games = async (me, b) => {
    b.innerHTML = '<div class="loading">Calcul de la taille des jeux...</div>';
    let r, first = true;
    try { do { if (!first) await sleep(500); r = await api('storage/games', { start: first }); first = false; if (!alive || me !== seq) return; } while (!r.Done); } catch (e) { b.innerHTML = `<div class="glass empty">${esc(e.message)}</div>`; return; }
    S.games = null; // les numéros des jeux ont été relus par le moteur
    const l = arr(r.Games).sort((a, c) => c.Size - a.Size), tot = l.reduce((s, g) => s + g.Size, 0);
    if (!l.length) { b.innerHTML = '<div class="glass empty">Aucun jeu trouvé.</div>'; return; }
    b.innerHTML = `<p class="tab-hint">${l.length} ${plural(l.length, 'jeu', 'jeux')}, ${fmtSize(tot)} au total.</p><section class="glass list">${l.map(g => `<div class="li sz"><span class="avatar ic">${esc(initials(g.Name))}<img src="/api/icon?id=${g.Id}&t=${TOKEN}" alt=""></span>
      <div class="grow"><h3>${esc(g.Name)}</h3><span class="path" title="${esc(g.Path)}">${esc(g.Launcher)}, ${esc(g.Path)}</span><span class="meter"><i style="width:${g.Size / Math.max(1, l[0].Size) * 100}%"></i></span></div><span class="num">${fmtSize(g.Size)}</span>
      <button class="btn icon" data-g="${g.Id}" title="Ouvrir le dossier" aria-label="Ouvrir le dossier">${icon('open')}</button></div>`).join('')}</section>`;
    reveal($('.list', b));
    $$('.avatar img', b).forEach(i => { i.onload = () => i.parentElement.classList.add('has'); i.onerror = () => i.remove(); });
    $$('[data-g]', b).forEach(x => x.onclick = () => api('games/folder', { id: +x.dataset.g }).catch(e => toast('Ouverture impossible', e.message, 'err')));
  };
  page.innerHTML = '<div class="loading">Lecture des disques...</div>';
  api('storage').then(s => {
    if (!alive) return; S.storage = s;
    if (!arr(s.Drives).some(d => d.Letter === S.stDrive)) S.stDrive = s.Scan.Drive || arr(s.Drives).find(d => d.Letter === 'C')?.Letter || arr(s.Drives)[0]?.Letter;
    if (!S.stDrive) { page.innerHTML = '<div class="glass empty">Aucun disque trouvé.</div>'; return; }
    page.innerHTML = '<div class="drives" id="sdrives"></div><div id="sbody"></div>'; tabs(); drives(); reveal($('#sdrives')); body();
  }).catch(e => { if (alive) page.innerHTML = `<div class="glass empty">${esc(e.message)}</div>`; });
}

/* ============================================================ DÉMARRAGE */
function renderStartup(page) {
  setHead('Démarrage', 'Programmes lancés avec Windows.');
  page.innerHTML = '<div class="loading">Lecture...</div>';
  api('startup').then(list => {
    if (current.id !== 'startup') return;
    list = arr(list);
    const head = () => { const on = list.filter(a => a.Enabled).length; $('#subtitle').textContent = `${on} ${plural(on, 'programme', 'programmes')} sur ${list.length} ${plural(on, 'se lance', 'se lancent')} avec Windows. Désactive ceux dont tu n'as pas besoin.`; };
    if (!list.length) { page.innerHTML = '<div class="glass empty">Aucun programme ne se lance au démarrage.</div>'; return; }
    head();
    page.innerHTML = `<section class="glass list">${list.map(a => `<div class="li ${a.Enabled ? '' : 'off'}">
        <div class="avatar">${esc(initials(a.Name))}</div>
        <div class="grow"><h3>${esc(a.Name)}</h3><span class="path" title="${esc(a.Command)}">${esc(a.Command)}</span></div>
        <span class="side-note">${esc(a.Scope)}</span>
        <button class="switch ${a.Enabled ? 'on' : ''}" role="switch" aria-checked="${a.Enabled}" data-id="${a.Id}" aria-label="${esc(a.Name)} au démarrage"></button></div>`).join('')}</section>`;
    reveal($('.list', page));
    $$('.switch', page).forEach(sw => sw.onclick = async () => {
      const a = list.find(x => x.Id == sw.dataset.id), en = !a.Enabled;
      sw.classList.add('wait');
      try { await api('startup/set', { id: a.Id, enabled: en }); a.Enabled = en; sw.classList.toggle('on', en); sw.setAttribute('aria-checked', en); sw.closest('.li').classList.toggle('off', !en); head(); toast(en ? 'Activé au démarrage' : 'Désactivé au démarrage', a.Name); }
      catch (e) { toast('Modification impossible', e.message, 'err'); }
      sw.classList.remove('wait');
    });
  }).catch(e => page.innerHTML = `<div class="glass empty">${esc(e.message)}</div>`);
}

/* ============================================================ RESTAURATION */
function renderSecurity(page) {
  const log = S.secTab === 'log';
  setHead('Restauration', log ? 'Historique de toutes les actions de GameTune.' : 'Tout ce que fait GameTune peut être annulé ici.', log ? `<button class="btn" id="lre">${icon('refresh')} Actualiser</button>` : '');
  setTabs([{ id: 'restore', label: 'Restauration' }, { id: 'log', label: 'Journal' }], S.secTab, t => { S.secTab = t; go('security'); });
  if (log) {
    page.innerHTML = '<pre class="glass log" id="logp" tabindex="0">Chargement...</pre>';
    const load = () => api('log').then(l => { const p = $('#logp'); if (p) { p.textContent = arr(l).join('\n') || 'Aucune action pour l\'instant.'; p.scrollTop = p.scrollHeight; } }).catch(e => toast('Lecture impossible', e.message, 'err'));
    load(); $('#lre').onclick = load;
    return;
  }
  page.innerHTML = `
    <section class="glass list">
      <div class="li"><div class="grow"><h3>Point de restauration automatique</h3><p>Crée un point de restauration Windows avant la première optimisation de chaque session.</p></div>
        <button class="switch ${settings.rp ? 'on' : ''}" id="rpAuto" role="switch" aria-checked="${settings.rp}" aria-label="Point de restauration automatique"></button></div>
      <div class="li"><div class="grow"><h3>Restauration système</h3><p>Crée un point maintenant, ou ouvre l'outil de Windows pour revenir à un point précédent.</p></div>
        <div class="acts"><button class="btn" id="rpOpen">Ouvrir l'outil</button><button class="btn" id="rpNew">${icon('plus')} Créer un point</button></div></div>
      <div class="li"><div class="grow"><h3>Annuler toutes les optimisations</h3><p>Remet les valeurs d'origine de tous les réglages et profils de jeu appliqués par GameTune.</p></div>
        <div class="acts"><button class="btn danger" id="revAll">${icon('undo')} Tout annuler</button></div></div>
    </section>
    <h2 class="group-h">Points de restauration</h2>
    <section class="glass list" id="rpList"><div class="loading">Lecture...</div></section>`;
  reveal(page);
  $('#rpAuto').onclick = e => { settings.rp = !settings.rp; e.currentTarget.classList.toggle('on', settings.rp); e.currentTarget.setAttribute('aria-checked', settings.rp); };
  $('#rpOpen').onclick = () => api('restore/open').catch(e => toast('Ouverture impossible', e.message, 'err'));
  const list = pts => {
    const el = $('#rpList'); if (!el) return; pts = arr(pts);
    el.innerHTML = pts.length ? pts.map(p => `<div class="li"><div class="avatar">${icon('security')}</div><div class="grow"><h3>${esc(p.Description)}</h3></div><span class="side-note">${esc(p.Date)}</span></div>`).join('')
      : '<div class="empty">Aucun point de restauration. La protection système est peut-être désactivée dans Windows.</div>';
  };
  api('restore').then(list).catch(e => { const el = $('#rpList'); if (el) el.innerHTML = `<div class="empty">${esc(e.message)}</div>`; });
  $('#rpNew').onclick = async e => {
    const b = e.currentTarget, label = b.innerHTML; b.disabled = true; b.textContent = 'Création, jusqu\'à 1 min...';
    try { list(await api('restore/create')); toast('Point de restauration créé'); } catch (er) { toast('Point non créé', er.message, 'err', 8000); }
    b.disabled = false; b.innerHTML = label;
  };
  $('#revAll').onclick = async () => {
    if (!await confirmBox('Annuler toutes les optimisations ?', 'Tous les réglages et profils de jeu appliqués par GameTune retrouvent leur valeur d\'origine.', 'Tout annuler', true)) return;
    try { const r = await api('tweaks/revertAll'); if (r.Failed) toast('Annulation incomplète', `${r.Failed} ${plural(r.Failed, 'élément n\'a pas pu être remis', 'éléments n\'ont pas pu être remis')}. Les valeurs d'origine sont gardées, détails dans le journal.`, 'warn', 9000); else toast('Valeurs d\'origine restaurées', `${r.Tweaks} ${plural(r.Tweaks, 'optimisation', 'optimisations')} et ${r.Profiles} ${plural(r.Profiles, 'profil', 'profils')} annulés. Redémarre le PC pour un effet complet.`, 'ok', 7000); S.tweaks = null; loadTweaks().catch(() => { }); }
    catch (e) { toast('Annulation impossible', e.message, 'err'); }
  };
}

/* ------------------------------------------------------------ boucles de fond */
let loadBusy = false;
async function pollLoad() {
  if (loadBusy || document.hidden) return;
  loadBusy = true;
  try {
    const r = await fetch('/live/', { headers: { 'X-GT-Token': TOKEN } }); if (!r.ok) return;
    const L = await r.json(); if (!L.Ready) { setTimeout(pollLoad, 400); return; }
    S.load = L;
    S.hist.push({ t: performance.now(), cpu: L.Cpu, gpu: L.Gpu, ram: L.Ram });
    while (S.hist.length > 2 && S.hist[1].t < performance.now() - 130000) S.hist.shift();
    paintLoad(); slideLive();
  } catch { } finally { loadBusy = false; }
}
function setBoost(n) {
  S.boost = n || 0;
  const on = S.boost > 0, b = $('#boostBtn'); b.classList.toggle('on', on); b.setAttribute('aria-checked', on); $('#boostBox').classList.toggle('on', on);
  $('#boostTxt').textContent = on ? `${S.boost} ${plural(S.boost, 'appli ralentie', 'applis ralenties')}` : 'Désactivé';
}
$('#boostBtn').onclick = async e => {
  const b = e.currentTarget; b.classList.add('wait');
  try {
    const was = S.boost > 0, r = await api('boost/toggle'); setBoost(r.Count);
    if (r.Count) toast('Boost en jeu activé', `${r.Count} ${plural(r.Count, 'application de fond passée', 'applications de fond passées')} en priorité basse.`);
    else if (was) toast('Boost en jeu désactivé', 'Priorités d\'origine restaurées.');
    else toast('Rien à ralentir', 'Aucune application de fond gourmande n\'est ouverte.');
  } catch (er) { toast('Boost impossible', er.message, 'err'); }
  b.classList.remove('wait');
};

/* ------------------------------------------------------------ fenêtre sans bordure (GameTune.exe) */
const host = window.chrome?.webview;
if (host) {
  const root = document.documentElement; root.classList.add('framed');
  $$('#winbar [data-w]').forEach(b => b.onclick = () => { b.blur(); host.postMessage(b.dataset.w); });
  $('#gripTop').onpointerdown = e => { if (e.button === 0) host.postMessage('top'); };
  host.addEventListener('message', e => {
    const max = e.data === 'max'; root.classList.toggle('maxed', max);
    const b = $('#winbar [data-w=max]'); b.title = max ? 'Restaurer' : 'Agrandir'; b.setAttribute('aria-label', b.title);
  });
  host.postMessage('state');
}

/* ------------------------------------------------------------ démarrage */
(async function boot() {
  buildNav();
  const badge = $('#adminBadge');
  try {
    S.init = await api('init');
    badge.classList.add(S.init.Admin ? 'ok' : 'ko');
    badge.title = S.init.Admin ? 'GameTune peut modifier les réglages de Windows' : 'Les optimisations échoueront sans les droits administrateur';
    badge.innerHTML = icon(S.init.Admin ? 'lock' : 'alert') + `<span>${S.init.Admin ? 'Droits administrateur' : 'Sans droits administrateur'}</span>`;
    if (!S.init.Admin) toast('Mode limité', 'GameTune n\'est pas lancé en administrateur : la plupart des optimisations échoueront.', 'warn', 8000);
  } catch (e) { badge.classList.add('ko'); badge.innerHTML = icon('alert') + '<span>Moteur injoignable</span>'; toast('Connexion au moteur impossible', e.message, 'err', 10000); }
  setInterval(() => api('heartbeat').catch(() => { }), 3000);
  api('heartbeat').catch(() => { });
  setInterval(pollLoad, 2000); pollLoad();
  go(store.get('page', 'home'));
  if (!S.tweaks) loadTweaks().catch(() => { });
})();
