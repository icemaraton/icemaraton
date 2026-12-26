// «Scena de mobil» (/overlay/?scene=mobile): one OBS Browser Source for the streamer's mobile streams,
// Full HD (1920×1080), transparent, separate from «Camera de control» (owner, 19 Dec 2026; named «mobile scene» by the owner). Only two
// boxes, in the bottom corners: the Sponsori one at a time (left) and the time left (right). Same
// look as the control scene's panels (shared .scc-* styles); no photo, no holes, no snow or notices.
// Drawn on a 1920×1080 grid and scaled to the source (2560×1440 = ×4/3). ?demo: sample data.

import { emptyData } from '../data/sample';
import type { SiteData, Sponsor } from '../data/types';
import { visibleSponsors } from '../lib/sponsorViews';
import { derive, initialState } from '../lib/derive';
import { monoDigits } from '../lib/format';
import { countdownTarget, secondTicker } from '../lib/tick';
import { selfUpdate } from './self-update';

const params = new URLSearchParams(location.search);
const calm = params.has('calm') || matchMedia('(prefers-reduced-motion: reduce)').matches;
const demo = params.has('demo');

// Bottom corners, 48 px in from the sides and 45 px up from the bottom, like «Camera de control».
const BOX = { spon: { x: 48, y: 879, w: 456, h: 156 }, timer: { x: 1344, y: 879, w: 528, h: 156 } };

document.getElementById('compact')!.hidden = true;
const root = document.getElementById('mobile')!;
root.hidden = false;
document.body.classList.add('scene-control');
document.body.classList.toggle('calm', calm);

const esc = (t: unknown) => String(t ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]!);
const pos = (b: { x: number; y: number; w: number; h: number }) => `left:${b.x}px;top:${b.y}px;width:${b.w}px;height:${b.h}px`;

root.innerHTML = `
  <section class="scc-panel scc-spon ssp-spon" style="${pos(BOX.spon)}"><div class="scc-one" data-spon></div></section>
  <section class="scc-panel scc-timer ssp-timer" style="${pos(BOX.timer)}">
    <p class="scc-tline"><span class="scc-tag" data-tag>LIVE</span><span class="scc-by" data-by></span></p>
    <div class="scc-clock">${['ZILE', 'ORE', 'MIN', 'SEC'].map((u, i) => `${i ? '<i class="scc-colon">:</i>' : ''}<div class="scc-cg"><b data-cg="${i}">--</b><span>${u}</span></div>`).join('')}</div>
  </section>`;

const $ = <T extends HTMLElement = HTMLElement>(sel: string) => root.querySelector<T>(sel)!;
const setText = (el: HTMLElement, t: string) => { if (el.textContent !== t) el.textContent = t; };

// The scene fills the Browser Source: 1920×1080 → ×1, 2560×1440 → ×4/3, a smaller preview → smaller.
function fit() {
  const k = Math.min(innerWidth / 1920, innerHeight / 1080) || 1;
  root.style.transform = Math.abs(k - 1) > 0.001 ? `scale(${k})` : '';
}
addEventListener('resize', fit);
fit();

let data: SiteData = emptyData();

// ---- Time left ---------------------------------------------------------------------
// The practice clock (old «Repetiție») still shows if one is running, as on the other scenes.
const rehearsing = (d: SiteData) => !!d.rehearsal && d.rehearsal.until > Date.now() && (d.status !== 'live' || demo);
function view(d: SiteData): SiteData {
  if (!rehearsing(d)) return d;
  const r = d.rehearsal!;
  return { ...d, loaded: true, status: 'live', endsAt: r.endsAt, pausedUntil: r.pausedUntil, doubleFrom: r.doubleFrom, doubleUntil: r.doubleUntil, doubleSponsor: r.doubleUntil ? d.doubleSponsor ?? null : null };
}
function drawTimer() {
  const d = view(data);
  const v = derive({ ...initialState(), now: Date.now() }, d);
  const st = !d.status || d.status === 'upcoming' ? 'upcoming' : d.status === 'ended' ? 'ended' : v.isFrozen ? 'frozen' : v.doubleNow ? 'double' : 'live';
  const test = !!data.testMode || rehearsing(data);
  const tag = $('[data-tag]');
  setText(tag, st === 'double' ? '×2 ORA DUBLĂ' : st === 'frozen' ? 'ÎNGHEȚAT' : st === 'ended' ? 'TIMPUL A EXPIRAT' : st === 'upcoming' ? 'ÎNCEPE ÎN' : test ? 'TEST' : 'LIVE');
  const tagState = test && st === 'live' ? 'test' : st;
  if (tag.dataset.state !== tagState) tag.dataset.state = tagState;
  setText($('[data-by]'), st === 'double' && d.doubleSponsor ? `de la ${d.doubleSponsor}` : '');
  // Each digit in a same-width box, so the seconds never shift sideways (the font has no fixed-width figures).
  [v.dd, v.hh, v.mm, v.ss].forEach((x, i) => {
    const el = $(`[data-cg="${i}"]`);
    if (el.dataset.v !== x) { el.dataset.v = x; el.innerHTML = monoDigits(x); }
  });
  if (root.dataset.state !== st) root.dataset.state = st;
  markLit();
}

// ---- Sponsori: one at a time, 12 s each, a calm fade out and in (as on «Camera de control»). ----
type Logo = { name: string; logo: string | null };
const SPON_MS = 12_000;
const FADE_MS = 1_000;
const logoHtml = (s: Logo) => `<div class="scc-logo" data-n="${esc(s.name.trim().toLowerCase())}">${s.logo ? `<img src="${esc(s.logo)}" alt="${esc(s.name)}">` : `<span>${esc((s.name || 'LOGO').toUpperCase())}</span>`}</div>`;
const sponEl = $('[data-spon]');
let sponList: Logo[] = [];
let sponKey = '';
let sponAt = 0;
let sponBusy = false;
function sponsorList(): Logo[] {
  const list: Sponsor[] = data.sponsors ? visibleSponsors(data.sponsors, Date.now(), 'overlay') : [];
  const real = list.filter((s) => s.tier === 'partner').map((s) => ({ name: s.name, logo: s.logo }));
  return real.length ? real : [{ name: 'LOGO', logo: null }];
}
/** Gold outline on the logo of the sponsor who offers this Ora dublă. */
function markLit() {
  const by = root.dataset.state === 'double' ? (view(data).doubleSponsor ?? '').trim().toLowerCase() : '';
  sponEl.querySelectorAll<HTMLElement>('.scc-logo').forEach((el) => el.classList.toggle('lit', !!by && el.dataset.n === by));
}
function drawSponsors() {
  const list = sponsorList();
  const key = JSON.stringify(list);
  if (key === sponKey) return;
  const cur = sponList[sponAt]?.name;
  sponKey = key; sponList = list;
  sponAt = Math.max(0, list.findIndex((s) => s.name === cur));
  if (!sponBusy) { sponEl.innerHTML = logoHtml(list[sponAt]); markLit(); }
}
function nextSponsor() {
  if (sponList.length < 2 || sponBusy) return;
  sponAt = (sponAt + 1) % sponList.length;
  if (calm) { sponEl.innerHTML = logoHtml(sponList[sponAt]); markLit(); return; }
  sponBusy = true;
  const out = sponEl.animate([{ opacity: 1 }, { opacity: 0 }], { duration: FADE_MS, easing: 'ease-in-out', fill: 'forwards' });
  out.onfinish = () => {
    sponEl.innerHTML = logoHtml(sponList[sponAt]);
    markLit();
    out.cancel();
    sponEl.animate([{ opacity: 0 }, { opacity: 1 }], { duration: FADE_MS, easing: 'ease-in-out' }).onfinish = () => { sponBusy = false; };
  };
}
window.setInterval(nextSponsor, SPON_MS);

function drawAll() {
  drawTimer();
  drawSponsors();
}
// Redrawn right as the clock's second changes, so it ticks like real seconds (src/lib/tick.ts).
secondTicker(Date.now, () => countdownTarget(view(data)), drawTimer);

if (demo) {
  void import('../demo/backend').then(({ DemoBackend }) => {
    const api = new DemoBackend();
    const sync = () => { data = api.toSiteData(); drawAll(); };
    api.subscribe(sync);
    sync();
    window.setInterval(sync, 2000);
  });
} else {
  selfUpdate(() => sponBusy);
  void import('./live').then(({ Live }) => {
    const live = new Live(data, {
      onData(patch) { data = { ...data, ...patch }; drawAll(); },
      onMe() {},
      onTest() {},
    }, { intervalMs: 3000, pollHidden: true });
    void live.start();
  });
}
drawAll();
