// «Camera de control» (/overlay/?scene=control): one OBS Browser Source, transparent. Drawn on a
// 1920×1080 grid and scaled to the source: 2560×1440 (2K, the owner's canvas) = ×4/3, sharp.
// Iceman's background photo sits under it in OBS; the game capture and the webcam go in the two
// framed holes (positions in HOLES below and on /mod → SETĂRI → Overlay OBS). On top it draws:
//   the timer (status, clock, Strâns towards the next milestone) · «Donează și alegi» (the price
//   list and the requests waiting, from part 'tasks') · the sponsor strip (main partner fixed,
//   partners and supporters two at a time in a slow carousel) · notices for each event ·
//   snow that stays faint and reacts: a sub puffs out of the webcam, bits twinkle, a donation
//   bursts from the timer (bigger for bigger amounts), a gift wave blows a blizzard across.
// Tests from /mod: «Testează pe stream» (part 'otest') plays the reactions with «TEST» names and a
// sample request in «Urmează»; «Repetiție» drives the clock (yellow TEST tag) and its test donations react.
// ?calm=1 (or reduced motion): no snow, no slides. ?frame=1: outlines the holes, for placing the
// sources. ?demo: sample data (window.__sc.sub() / bits() / gift(n) / donate(n) to try reactions).

import { trollHot } from '../data/content';
import { emptyData } from '../data/sample';
import type { SiteData, Sponsor, TickerItem } from '../data/types';
import { visibleSponsors } from '../lib/sponsorViews';
import { tickerItem } from '../lib/events';
import { derive, initialState } from '../lib/derive';
import { countdownTarget, secondTicker } from '../lib/tick';
import { monoDigits } from '../lib/format';
import { carried, selfUpdate } from './self-update';

const params = new URLSearchParams(location.search);
const calm = params.has('calm') || matchMedia('(prefers-reduced-motion: reduce)').matches;
const demo = params.has('demo');

/** Where the OBS sources go (px in the 1920×1080 scene). */
export const HOLES = { game: { x: 48, y: 45, w: 1248, h: 702 }, cam: { x: 1344, y: 45, w: 528, h: 297 } };
// Owner, 14 Dec 2026: sponsor strip 174 tall, its bottom in line with «Donează și alegi»; later the same
// day a wider right column for a bigger webcam, so the game and the sponsor strip got narrower.
// Every value is a multiple of 3, so the 2K source (×4/3) lands on whole pixels.
const BOX = { timer: { x: 1344, y: 360, w: 528, h: 180 }, tasks: { x: 1344, y: 558, w: 528, h: 477 }, spon: { x: 48, y: 861, w: 1248, h: 174 } };

document.getElementById('compact')!.hidden = true;
const root = document.getElementById('control')!;
root.hidden = false;
document.body.classList.add('scene-control');
document.body.classList.toggle('calm', calm);
document.body.classList.toggle('frame', params.has('frame'));

const esc = (t: unknown) => String(t ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]!);
const pos = (b: { x: number; y: number; w: number; h: number }) => `left:${b.x}px;top:${b.y}px;width:${b.w}px;height:${b.h}px`;
const euro = (n: number) => (Number.isInteger(n) ? String(n) : n.toFixed(2).replace('.', ',')) + ' €';

// The background photo (uploaded on /mod) is drawn here, with the game and webcam places cut out, so
// the sponsor strip can be real frosted glass over it. OBS: game and webcam under this source.
const cut = (b: { x: number; y: number; w: number; h: number }) => `M${b.x} ${b.y}H${b.x + b.w}V${b.y + b.h}H${b.x}Z`;
const CLIP = `path(evenodd, 'M0 0H1920V1080H0Z ${cut(HOLES.game)} ${cut(HOLES.cam)}')`;

root.innerHTML = `
  <div class="scc-bg" data-bg style="clip-path:${CLIP}"></div>
  <div class="scc-hole" id="scc-game" style="${pos(HOLES.game)}"><span data-hole="game"></span></div>
  <div class="scc-hole" id="scc-cam" style="${pos(HOLES.cam)}"><span data-hole="cam"></span></div>
  <section class="scc-panel scc-timer" id="scc-timer" style="${pos(BOX.timer)}">
    <p class="scc-tline"><span class="scc-tag" data-tag>LIVE</span><span class="scc-by" data-by></span></p>
    <div class="scc-clock" data-clock>${['ZILE', 'ORE', 'MIN', 'SEC'].map((u, i) => `${i ? '<i class="scc-colon">:</i>' : ''}<div class="scc-cg"><b data-cg="${i}">00</b><span>${u}</span></div>`).join('')}
      <div class="tm-gain scc-gain" data-gain aria-hidden="true"><span class="tg-l" data-gainl>TIMP ADĂUGAT</span><span class="tg-v" data-gainv></span></div></div>
    <p class="scc-raised"><span>Strâns</span><b data-raised>0 €</b></p>
  </section>
  <section class="scc-panel scc-tasks" id="scc-tasks" style="${pos(BOX.tasks)}">
    <p class="scc-lbl scc-thead"><span>Donează și alegi</span><span class="scc-x2">Timp ×2</span></p>
    <div class="scc-menu" data-menu></div>
    <p class="scc-qhead"><span class="scc-lbl dim">Urmează</span><span class="scc-lbl" data-pending>0</span></p>
    <div class="scc-queue" data-queue></div>
  </section>
  <section class="scc-panel scc-spon" id="scc-spon" style="${pos(BOX.spon)}">
    <div class="scc-one" data-spon></div>
    <div class="scc-mile">
      <p class="scc-mhead"><span class="scc-lbl" data-mtag>Următorul milestone</span><b data-mleft></b></p>
      <p class="scc-mtitle" data-mtitle></p>
      <div class="scc-mbar"><span data-mbar></span></div>
      <p class="scc-mof" data-mof></p>
    </div>
  </section>
  <canvas class="scc-snow" data-snow width="1920" height="1080"></canvas>
  <div class="scc-toast" data-toast style="left:${HOLES.cam.x + 16}px;top:${HOLES.cam.y + HOLES.cam.h - 46}px;max-width:${HOLES.cam.w - 32}px"></div>
  <div class="scc-frost" data-frost></div>
  <canvas class="scc-ice" data-ice width="1920" height="1080"></canvas>`;

const $ = <T extends HTMLElement = HTMLElement>(sel: string) => root.querySelector<T>(sel)!;
const setText = (el: HTMLElement, t: string) => { if (el.textContent !== t) el.textContent = t; };

// The scene fills the Browser Source: 2560×1440 → ×4/3, 1920×1080 → ×1, a smaller preview window → smaller.
// With ?frame=1 the holes show the sizes and positions to use in OBS at the source's real size.
let K = 1;
function fit() {
  K = Math.min(innerWidth / 1920, innerHeight / 1080) || 1;
  root.style.transform = Math.abs(K - 1) > 0.001 ? `scale(${K})` : '';
  const r = (n: number) => Math.round(n * K);
  for (const [id, b, label] of [['game', HOLES.game, 'GAME'], ['cam', HOLES.cam, 'WEBCAM']] as const) {
    setText($(`[data-hole="${id}"]`), `${label} · ${r(b.w)}×${r(b.h)} la x ${r(b.x)}, y ${r(b.y)}`);
  }
  sizeSnow?.();
  sizeIce?.();
}
let sizeIce: (() => void) | null = null;
let sizeSnow: (() => void) | null = null;
addEventListener('resize', fit);
fit();

let data: SiteData = emptyData();

// ---- Timer ------------------------------------------------------------------------
// «Repetiție» on /mod: before the marathon the practice clock takes over (the real one is untouched).
const rehearsing = (d: SiteData) => !!d.rehearsal && d.rehearsal.until > Date.now() && (d.status !== 'live' || demo);
function view(d: SiteData): SiteData {
  if (!rehearsing(d)) return d;
  const r = d.rehearsal!;
  return { ...d, loaded: true, status: 'live', endsAt: r.endsAt, pausedUntil: r.pausedUntil, doubleFrom: r.doubleFrom, doubleUntil: r.doubleUntil, doubleSponsor: r.doubleUntil ? d.doubleSponsor ?? null : null };
}
// Time added (owner, 20 Dec 2026: a +6:00 sub was easy to miss here): the same moment as the small timer piece.
// The clock dims, «TIMP ADĂUGAT +6:00» grows in and holds, then the digits jump to the new time; more time
// arriving meanwhile adds up in the same moment. Not in calm / reduced motion.
let shown = -1;
let shownAt = 0;
let gain: { delta: number; last: number; at: number } | null = null;
const ranDown = (since: number, st: string) => (st === 'frozen' ? 0 : Math.round((Date.now() - since) / 1000));
const pad2 = (n: number) => String(n).padStart(2, '0');
const fmtGain = (sec: number) => {
  const s = Math.round(sec), h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), x = s % 60;
  return `+${h ? `${h}:${pad2(m)}:${pad2(x)}` : `${m}:${pad2(x)}`}`;
};
/** true while the moment plays: the digits keep the old time until it ends. */
function gainMoment(total: number, st: string): boolean {
  if (data.loaded === false && !rehearsing(data)) { shown = -1; return false; }
  if (gain) {
    const more = total - gain.last + ranDown(gain.at, st);
    if (more > 5) { gain.delta += more; setText($('[data-gainv]'), fmtGain(gain.delta)); }
    gain.last = total; gain.at = Date.now();
    return true;
  }
  const canGain = st === 'live' || st === 'frozen' || st === 'double';
  const added = shown >= 0 ? total - shown + ranDown(shownAt, st) : 0;
  shown = total; shownAt = Date.now();
  if (!canGain || calm || added <= 5) return false;
  const box = $('#scc-timer'), g = $('[data-gain]');
  gain = { delta: added, last: total, at: Date.now() };
  setText($('[data-gainl]'), st === 'double' ? 'TIMP ADĂUGAT · ×2' : 'TIMP ADĂUGAT');
  setText($('[data-gainv]'), fmtGain(gain.delta));
  box.classList.add('gaining');
  g.classList.remove('go'); void g.offsetWidth; g.classList.add('go');
  window.setTimeout(() => {
    box.classList.remove('gaining');
    shown = gain!.last; shownAt = Date.now();
    gain = null;
    drawTimer();
  }, 1450);
  return true;
}
function drawTimer() {
  const d = view(data);
  const v = derive({ ...initialState(), now: Date.now() }, d);
  const st = !d.status || d.status === 'upcoming' ? 'upcoming' : d.status === 'ended' ? 'ended' : v.isFrozen ? 'frozen' : v.doubleNow ? 'double' : 'live';
  const test = !!data.testMode || rehearsing(data);
  const tag = $('[data-tag]');
  setText(tag, st === 'double' ? '×2 ORA DUBLĂ' : st === 'frozen' ? 'ÎNGHEȚAT' : st === 'ended' ? 'TIMPUL A EXPIRAT' : st === 'upcoming' ? 'ÎNCEPE ÎN' : test ? 'TEST' : 'LIVE');
  const tagState = test && st === 'live' ? 'test' : st;
  if (tag.dataset.state !== tagState) tag.dataset.state = tagState;   // only on a change: the attribute restyles the whole scene
  setText($('[data-by]'), st === 'double' && d.doubleSponsor ? `de la ${d.doubleSponsor}` : '');
  // Each digit in a same-width box, so the seconds never shift sideways (the font has no fixed-width figures).
  const total = ((Number(v.dd) * 24 + Number(v.hh)) * 60 + Number(v.mm)) * 60 + Number(v.ss);
  if (!gainMoment(total, st)) [v.dd, v.hh, v.mm, v.ss].forEach((x, i) => {
    const el = $(`[data-cg="${i}"]`);
    if (el.dataset.v !== x) { el.dataset.v = x; el.innerHTML = monoDigits(x); }
  });
  if (root.dataset.state !== st) { if (st === 'frozen') freezeIce(true); else if (root.dataset.state === 'frozen') freezeIce(false); }
  if (root.dataset.state !== st) root.dataset.state = st;
  // The whole sum raised so far (not the step to the next milestone).
  setText($('[data-raised]'), data.raised || '0 €');
  // Next milestone, in the sponsor strip (owner, 14 Dec 2026: in place of the partner boxes).
  setText($('[data-mtag]'), v.allGoalsDone ? 'Toate milestone-urile' : 'Următorul milestone');
  setText($('[data-mleft]'), v.nextLeft.toUpperCase());
  setText($('[data-mtitle]'), v.hasNextGoal ? v.nextNoTitle : 'Deblocate!');
  setText($('[data-mof]'), v.nextOf);
  const bar = $('[data-mbar]');
  if (bar.style.width !== v.nextBar) bar.style.width = v.nextBar;
}

// ---- Sponsors (owner, 14 Dec 2026): one box, the Sponsori one at a time, each SPON_MS, then a fade
// out and in (no slides). Only real sponsors (one «LOGO» if there are none). No partner boxes: the
// next milestone sits next to it instead.
type Logo = { name: string; logo: string | null };
const SPON_MS = 12_000;
const FADE_MS = 1_000;
const EMPTY: Logo = { name: 'LOGO', logo: null };
const logoHtml = (s: Logo) => `<div class="scc-logo" data-n="${esc(s.name.trim().toLowerCase())}">${s.logo ? `<img src="${esc(s.logo)}" alt="${esc(s.name)}">` : `<span>${esc((s.name || 'LOGO').toUpperCase())}</span>`}</div>`;
function sponsorList(): Logo[] {
  const list: Sponsor[] = data.sponsors ? visibleSponsors(data.sponsors, Date.now(), 'overlay') : [];
  return list.filter((s) => s.tier === 'partner').map((s) => ({ name: s.name, logo: s.logo }));
}
/** Gold outline on the logo of the sponsor who offers this Ora dublă. */
function markLit() {
  const by = root.dataset.state === 'double' ? (view(data).doubleSponsor ?? '').trim().toLowerCase() : '';
  document.querySelectorAll<HTMLElement>('#scc-spon .scc-logo').forEach((el) => el.classList.toggle('lit', !!by && el.dataset.n === by));
}
/** `per` logos at a time from a list, fading to the next group. */
class Fader {
  private list: Logo[] = [];
  private key = '';
  private at = 0;
  private busy = false;
  constructor(private el: HTMLElement, private per: number) {}
  private html() { return Array.from({ length: this.per }, (_, i) => logoHtml(this.list[(this.at + i) % this.list.length])).join(''); }
  set(list: Logo[]) {
    const full = list.length >= this.per ? list : [...list, ...Array.from({ length: this.per - list.length }, () => EMPTY)];
    const key = JSON.stringify(full);
    if (key === this.key) return;
    // The logo on screen stays if it's still on the list; otherwise start from the first.
    const cur = this.list[this.at]?.name;
    this.key = key; this.list = full;
    const keep = full.findIndex((s) => s.name === cur);
    this.at = keep >= 0 ? keep - (keep % this.per) : 0;
    if (!this.busy) this.el.innerHTML = this.html();
  }
  next() {
    if (this.list.length <= this.per || this.busy) return;
    this.at = (this.at + this.per) % this.list.length;
    this.busy = true;
    const out = this.el.animate([{ opacity: 1 }, { opacity: 0 }], { duration: FADE_MS, easing: 'ease-in-out', fill: 'forwards' });
    out.onfinish = () => {
      this.el.innerHTML = this.html();
      markLit();
      out.cancel();
      this.el.animate([{ opacity: 0 }, { opacity: 1 }], { duration: FADE_MS, easing: 'ease-in-out' }).onfinish = () => { this.busy = false; };
    };
  }
}
const sponBox = new Fader($('[data-spon]'), 1);
function drawSponsors() {
  sponBox.set(sponsorList());
  markLit();
}
window.setInterval(() => sponBox.next(), SPON_MS);

// ---- «Donează și alegi» -------------------------------------------------------------
const knownTasks = new Set<number>();
/** Notes already shown, by request id: a note written on /mod later lights its request up once. */
const knownNotes = new Map<number, string>();
let testReq: { item: { id: number; price: number; title: string; name: string; at: number; note?: string | null }; until: number } | null = null;
let tasksFirst = true;
let menuKey = '';
let queueKey = '';
function drawTasks() {
  const t = data.tasks;
  const menu = t?.menu ?? [];
  const mk = JSON.stringify(menu);
  if (mk !== menuKey) {
    menuKey = mk;
    $('[data-menu]').innerHTML = menu.length
      // The «Legendar» task first, in the same foil bar as on «Alerte troll» (owner, 26 Dec 2026).
      ? [...menu].sort((a, b) => Number(b.price === trollHot.price) - Number(a.price === trollHot.price)).map((m) => m.price === trollHot.price
        ? `<div class="scc-hot" data-price="${m.price}"><i class="tr-edge" aria-hidden="true"></i><em>${esc(trollHot.tag)}</em><span>${esc(m.title)}</span><b>${euro(m.price)}</b></div>`
        : `<div class="scc-row" data-price="${m.price}"><span>${esc(m.title)}</span><b>${euro(m.price)}</b></div>`).join('')
      : '<p class="scc-more">Lista se completează pe /mod.</p>';
  }
  // «Testează pe stream»: a sample request on top for a few seconds (never stored).
  // Wheel «Alege campion» / «Alege linie» wins (migration 20270101400000) join the line with «Roată» in place of
  // a price, the winner's pick as their note; negative ids keep them apart from the donation requests.
  const wheel = (t?.wheel ?? []).map((w) => ({ ...w, id: -w.id, price: 0, wheel: true }));
  const queue = [...(testReq && testReq.until > Date.now() ? [testReq.item] : []), ...(t?.queue ?? []), ...wheel]
    .sort((a, b) => +new Date(a.at) - +new Date(b.at)) as ({ id: number; price: number; title: string; name: string; at: number; note?: string | null; wheel?: boolean })[];
  const pending = (t?.pending ?? (t?.queue ?? []).length) + wheel.length + (testReq && testReq.until > Date.now() ? 1 : 0);
  const fresh = queue.filter((q) => !knownTasks.has(q.id));
  queue.forEach((q) => knownTasks.add(q.id));
  const noted = new Set(queue.filter((q) => q.note && knownNotes.get(q.id) !== q.note && !fresh.includes(q)).map((q) => q.id));
  queue.forEach((q) => knownNotes.set(q.id, q.note ?? ''));
  const box = $('[data-queue]');
  // Same requests, same count and same box size as last time: leave the list as it is (no rebuild, no
  // measuring every poll, and a «new» highlight still running isn't cut short).
  const qk = JSON.stringify([queue.map((q) => [q.id, q.price, q.name, q.title, q.note ?? '']), pending, box.clientHeight]);
  // Requests already waiting when the page (re)loads aren't announced: «first» lasts until the real list is here.
  if (qk === queueKey && !fresh.length && !noted.size) { if (t) tasksFirst = false; return; }
  queueKey = qk;
  // One line per request (owner, 20 Dec 2026: only two fitted, a third was hidden): the note («Ce a ales»)
  // takes the title's place, since the price list above already says what each price is.
  const item = (q: (typeof queue)[number]) => `<div class="scc-q${!tasksFirst && (fresh.includes(q) || noted.has(q.id)) ? ' new' : ''}"><b>${q.wheel ? 'Roată' : euro(q.price)}</b><span><i>${esc(q.name)}</i> · ${q.note ? `<em>${esc(q.note)}</em>` : esc(q.title)}</span></div>`;
  if (!queue.length) box.innerHTML = '<p class="scc-more">Nimic deocamdată.</p>';
  else {
    // As many whole requests as fit, then «+N în așteptare».
    let n = queue.length;
    box.innerHTML = queue.map(item).join('') + (pending > n ? `<p class="scc-more">+${pending - n} în așteptare</p>` : '');
    while (n > 0 && box.scrollHeight > box.clientHeight + 1) {
      n--;
      box.innerHTML = queue.slice(0, n).map(item).join('') + `<p class="scc-more">+${pending - n} în așteptare</p>`;
    }
  }
  setText($('[data-pending]'), String(pending));
  $('[data-pending]').classList.toggle('on', pending > 0);
  if (!tasksFirst) for (const q of fresh) {
    if (q.wheel) { window.setTimeout(() => toast(`${q.name} a câștigat: ${q.title}`), 600); continue; }
    $(`[data-price="${q.price}"]`)?.animate([{ background: 'rgba(63,208,255,.28)' }, { background: 'transparent' }], { duration: 1600 });
    $('#scc-tasks').animate([{ borderColor: '#3FD0FF' }, { borderColor: '#1E4560' }], { duration: 1600 });
    window.setTimeout(() => toast(`${q.name} a ales: ${q.title}`), 1600);
  }
  if (t) tasksFirst = false;
}

// ---- Notices -------------------------------------------------------------------------
const toastQ: string[] = [];
let toastBusy = false;
function toast(text: string) {
  toastQ.push(text);
  if (toastQ.length > 6) toastQ.shift();
  if (!toastBusy) void nextToast();
}
async function nextToast() {
  const el = $('[data-toast]');
  const text = toastQ.shift();
  if (text === undefined) { toastBusy = false; return; }
  toastBusy = true;
  el.textContent = text;
  el.classList.add('show');
  await new Promise((r) => setTimeout(r, 2800));
  el.classList.remove('show');
  await new Promise((r) => setTimeout(r, 450));
  void nextToast();
}

// ---- Snow ------------------------------------------------------------------------------
type Flake = { k: 'f' | 'b' | 'g'; x: number; y: number; r: number; v?: number; vx?: number; vy?: number; a?: number; ph: number; life: number; col?: string; amb?: boolean };
const cv = $<HTMLCanvasElement>('[data-snow]');
const cx = cv.getContext('2d')!;
// Drawn at the source's real resolution (2K = 2560×1440 pixels) in 1920×1080 units, so flakes stay sharp.
sizeSnow = () => {
  const k = K * (window.devicePixelRatio || 1);
  cv.width = Math.round(1920 * k); cv.height = Math.round(1080 * k);
  cx.setTransform(k, 0, 0, k, 0, 0);
};
sizeSnow();
let P: Flake[] = [];
let wind = 0;
const W = 1920, H = 1080;
const centerOf = (b: { x: number; y: number; w: number; h: number }) => [b.x + b.w / 2, b.y + b.h / 2, b.w, b.h] as const;
function fall(n: number, big = 1, fast = 1) {
  for (let i = 0; i < n; i++) P.push({ k: 'f', x: Math.random() * W * 1.1 - W * 0.05, y: -Math.random() * H * 0.6 - 6, r: (Math.random() * 1.6 + 1) * big, v: (Math.random() * 1.1 + 1) * fast, a: Math.random() * 0.4 + 0.45, ph: Math.random() * 6, life: 1 });
}
function burst(b: { x: number; y: number; w: number; h: number }, n: number, spd: number, col: string) {
  const [x0, y0, w, h] = centerOf(b);
  const rgb = rgbOf(col);
  for (let i = 0; i < n; i++) {
    const an = Math.random() * Math.PI * 2, sp = (Math.random() * 0.7 + 0.3) * spd;
    P.push({ k: 'b', x: x0 + (Math.random() - 0.5) * w * 0.6, y: y0 + (Math.random() - 0.5) * h * 0.6, vx: Math.cos(an) * sp, vy: Math.sin(an) * sp - 1.2, r: Math.random() * 2.2 + 1.2, col: rgb, ph: 0, life: 1 });
  }
}
function glints(n: number) {
  for (let i = 0; i < n; i++) P.push({ k: 'g', x: Math.random() * W, y: -Math.random() * H * 0.5 - 6, r: Math.random() * 1.4 + 1, v: Math.random() * 0.9 + 1.1, ph: Math.random() * 6, life: 1 });
}
// Colour as a fixed rgb() and the alpha as globalAlpha: no new colour string per flake per frame.
const rgbOf = (col: string) => col.replace(/rgba\((\d+),(\d+),(\d+),A\)/, 'rgb($1,$2,$3)');
function loop() {
  if (Math.random() < 0.05) P.push({ k: 'f', x: Math.random() * W, y: -6, r: Math.random() * 1.6 + 0.9, v: Math.random() * 0.45 + 0.45, a: Math.random() * 0.2 + 0.15, ph: Math.random() * 6, life: 1, amb: true });
  wind *= 0.985;
  cx.clearRect(0, 0, W, H);
  // Update, draw and drop finished flakes in place (no new array every frame).
  let keep = 0;
  for (let i = 0; i < P.length; i++) {
    const p = P[i];
    p.ph += 0.03;
    if (p.k === 'b') {
      p.vx! *= 0.95; p.vy = p.vy! * 0.95 + 0.09; p.x += p.vx! + wind * 1.8; p.y += p.vy; p.life -= 0.008;
      cx.fillStyle = p.col!;
      cx.globalAlpha = Math.max(0, p.life * 0.95);
    } else if (p.k === 'g') {
      p.y += p.v!; p.x += Math.sin(p.ph) * 0.55 + wind * 1.8;
      const tw = 0.45 + 0.55 * Math.abs(Math.sin(p.ph * 2.4));
      cx.fillStyle = 'rgb(190,240,255)';
      cx.globalAlpha = tw;
      if (tw > 0.85) { cx.fillRect(p.x - p.r * 2.4, p.y - 0.7, p.r * 4.8, 1.4); cx.fillRect(p.x - 0.7, p.y - p.r * 2.4, 1.4, p.r * 4.8); }
    } else {
      p.y += p.v! * (1 + Math.abs(wind) * 0.35); p.x += wind * (p.amb ? 1.8 : 2.5) + Math.sin(p.ph * 0.4) * 0.28;
      cx.fillStyle = 'rgb(223,246,255)';
      cx.globalAlpha = p.a!;
    }
    cx.beginPath(); cx.arc(p.x, p.y, p.r, 0, 7); cx.fill();
    if (p.life > 0 && p.y < H + 8 && p.x > -60 && p.x < W + 60) P[keep++] = p;
  }
  P.length = keep;
  cx.globalAlpha = 1;
  if (P.length > 1600) P.splice(0, P.length - 1600);
  requestAnimationFrame(loop);
}
if (!calm) requestAnimationFrame(loop);

// ---- Events: each one gets its own reaction ----------------------------------------------
let lastId: number | null = null;
function react(t: TickerItem) {
  const qty = t.qty ?? 0;
  toast(`${t.user} · ${t.what}${t.time !== '—' ? ` · ${t.time}` : ''}`);
  if (!calm && t.time !== '—') root.querySelectorAll<HTMLElement>('[data-cg]').forEach((b) => b.animate([{ color: '#3FD0FF' }, { color: '' }], { duration: 900 }));
  if (calm) return;
  if (t.kind === 'sub' || t.kind === 'resub') { burst(HOLES.cam, 22, 3.6, 'rgba(223,246,255,A)'); fall(30); }
  else if (t.kind === 'bits') glints(Math.min(120, 20 + Math.round(qty / 16)));
  else if (t.kind === 'gift') { wind = Math.min(4.5, 1.8 + qty / 12); fall(Math.min(420, 60 + qty * 12), 1.1, 2.2); }
  else if (t.kind === 'donation') { burst(BOX.timer, Math.min(70, 16 + qty * 1.2), 3.4 + Math.min(qty, 100) / 18, 'rgba(63,208,255,A)'); fall(Math.min(120, 10 + qty * 2.4), 1.5, 1.1); }
}
function queueEvents(items: TickerItem[], first: boolean) {
  for (const t of items) {
    if (t.id === undefined || (lastId !== null && t.id <= lastId)) continue;
    if (!first && lastId !== null) react(t);
    lastId = Math.max(lastId ?? 0, t.id);
  }
}

// ---- Freeze: ice on the extreme margins ------------------------------------------------------
// Frost crystals grow in from the four edges (bigger in the corners), icicles hang from the top edge,
// and a faint haze frames the screen; on unfreeze it all melts away. Only in the margins (≤ ~50 px):
// the game and webcam holes start 54 px in. Precomputed once, drawn by growth.
type Seg = { x1: number; y1: number; x2: number; y2: number; w: number; t0: number };
type Icicle = { x: number; w: number; len: number; t0: number };
const iceCv = $<HTMLCanvasElement>('[data-ice]');
const ice = iceCv.getContext('2d')!;
let rnd = 7;
const rand = () => { rnd = (rnd * 16807) % 2147483647; return (rnd - 1) / 2147483646; };
const SEGS: Seg[] = [];
const ICICLES: Icicle[] = [];
function crystal(x: number, y: number, ang: number, len: number, depth: number, t0: number) {
  const x2 = x + Math.cos(ang) * len, y2 = y + Math.sin(ang) * len;
  SEGS.push({ x1: x, y1: y, x2, y2, w: Math.max(0.7, depth * 0.6), t0 });
  if (depth <= 0 || len < 5) return;
  // Side needles every third of the way, ±60° like real frost, shorter each generation.
  for (let i = 1; i <= 2; i++) {
    const f = i / 3, bx = x + (x2 - x) * f, by = y + (y2 - y) * f, bl = len * (0.42 - i * 0.08) * (0.8 + rand() * 0.4);
    crystal(bx, by, ang - Math.PI / 3, bl, depth - 1, t0 + f * 0.25);
    crystal(bx, by, ang + Math.PI / 3, bl, depth - 1, t0 + f * 0.25);
  }
  crystal(x2, y2, ang + (rand() - 0.5) * 0.5, len * 0.45, depth - 1, t0 + 0.25);
}
(function build() {
  const edge = (n: number, at: (i: number) => [number, number, number], corner: (i: number) => number) => {
    for (let i = 0; i < n; i++) {
      const [x, y, inward] = at(i);
      const c = corner(i);   // 0 = middle of an edge … 1 = right at a corner
      // At most ~50 px deep: the game and webcam holes start 54 px in, so the ice never covers them.
      const len = 9 + rand() * 18 + c * c * 22;
      if (rand() < 0.3 + c * 0.7) crystal(x, y, inward + (rand() - 0.5) * 0.9, len, len > 26 ? 3 : 2, 0.1 + rand() * 0.35 + (1 - c) * 0.25);
    }
  };
  const nearC = (p: number, L: number) => Math.max(0, 1 - Math.min(p, L - p) / 260);
  edge(130, (i) => [i * 15 + rand() * 8, 0, Math.PI / 2], (i) => nearC(i * 15, 1920));
  edge(130, (i) => [i * 15 + rand() * 8, 1080, -Math.PI / 2], (i) => nearC(i * 15, 1920));
  edge(74, (i) => [0, i * 15 + rand() * 8, 0], (i) => nearC(i * 15, 1080));
  edge(74, (i) => [1920, i * 15 + rand() * 8, Math.PI], (i) => nearC(i * 15, 1080));
  for (let x = 4; x < 1920; x += 10 + rand() * 26) {
    const c = Math.max(0, 1 - Math.min(x, 1920 - x) / 500);
    if (rand() < 0.55 + c * 0.3) ICICLES.push({ x, w: 3 + rand() * 6, len: 8 + rand() * 20 + c * 14, t0: 0.15 + rand() * 0.5 });
  }
})();
let iceT = 0;          // 0 = gone … 1 = fully grown
let iceTarget = 0;
let iceAnim = 0;
function drawIce() {
  const k = iceT;
  ice.clearRect(0, 0, 1920, 1080);
  if (k <= 0) return;
  // Haze along the margins.
  const haze = (x0: number, y0: number, x1: number, y1: number, rx: number, ry: number, rw: number, rh: number) => {
    const g = ice.createLinearGradient(x0, y0, x1, y1);
    g.addColorStop(0, `rgba(220,242,255,${0.2 * k})`); g.addColorStop(1, 'rgba(220,242,255,0)');
    ice.fillStyle = g; ice.fillRect(rx, ry, rw, rh);
  };
  haze(0, 0, 0, 38, 0, 0, 1920, 38); haze(0, 1080, 0, 1042, 0, 1042, 1920, 38);
  haze(0, 0, 38, 0, 0, 0, 38, 1080); haze(1920, 0, 1882, 0, 1882, 0, 38, 1080);
  // Crystals, growing from their root outward.
  ice.lineCap = 'round';
  for (const s of SEGS) {
    const p = Math.min(1, Math.max(0, (k - s.t0) / 0.35));
    if (p <= 0) continue;
    ice.strokeStyle = `rgba(232,247,255,${0.55 + 0.35 * (s.w > 1.4 ? 1 : 0)})`;
    ice.lineWidth = s.w;
    ice.beginPath(); ice.moveTo(s.x1, s.y1); ice.lineTo(s.x1 + (s.x2 - s.x1) * p, s.y1 + (s.y2 - s.y1) * p); ice.stroke();
  }
  // Icicles along the top edge.
  for (const c of ICICLES) {
    const p = Math.min(1, Math.max(0, (k - c.t0) / 0.4));
    if (p <= 0) continue;
    const L = c.len * p;
    const g = ice.createLinearGradient(0, 0, 0, L);
    g.addColorStop(0, 'rgba(240,250,255,0.9)'); g.addColorStop(0.6, 'rgba(200,236,255,0.55)'); g.addColorStop(1, 'rgba(160,220,255,0.15)');
    ice.fillStyle = g;
    ice.beginPath(); ice.moveTo(c.x - c.w / 2, 0); ice.lineTo(c.x + c.w / 2, 0); ice.lineTo(c.x + c.w * 0.08, L); ice.closePath(); ice.fill();
    ice.fillStyle = 'rgba(255,255,255,0.55)'; ice.fillRect(c.x - c.w * 0.25, 0, Math.max(1, c.w * 0.18), L * 0.6);
  }
}
function freezeIce(on: boolean) {
  iceTarget = on ? 1 : 0;
  if (calm) { iceT = iceTarget; drawIce(); return; }
  cancelAnimationFrame(iceAnim);
  const from = iceT, start = performance.now(), dur = on ? 2600 : 1400;
  const step = (now: number) => {
    const t = Math.min(1, (now - start) / dur);
    iceT = from + (iceTarget - from) * (on ? 1 - Math.pow(1 - t, 2) : t);
    iceCv.style.opacity = on ? '1' : String(1 - t * 0.6);
    drawIce();
    if (t < 1) iceAnim = requestAnimationFrame(step);
    else if (!on) { iceT = 0; iceCv.style.opacity = '1'; drawIce(); }
  };
  iceAnim = requestAnimationFrame(step);
}
sizeIce = () => {
  const k = K * (window.devicePixelRatio || 1);
  iceCv.width = Math.round(1920 * k); iceCv.height = Math.round(1080 * k);
  ice.setTransform(k, 0, 0, k, 0, 0);
  drawIce();
};
sizeIce();

// ---- Tests from /mod ------------------------------------------------------------------------
let testSeq = 0;
const testItem = (kind: string, qty: number, secs: number) =>
  tickerItem({ id: -(++testSeq), kind, tier: '1000', quantity: qty, currency: 'EUR', seconds_added: secs, user_name: 'TEST', user_login: null });
const later = (ms: number, f: () => void) => window.setTimeout(f, ms);
function testRequest() {
  const menu = data.tasks?.menu ?? [];
  const m = menu.find((x) => x.price === 10) ?? menu[0];
  if (!m) return;
  testReq = { item: { id: -1e9, price: m.price, title: m.title, name: 'TEST', at: Date.now() }, until: Date.now() + 12_000 };
  drawTasks();
  later(12_100, () => { testReq = null; drawTasks(); });
}
function runTest(kind: string) {
  if (kind === 'event') {
    react(testItem('sub', 1, 360));
    later(1400, () => react(testItem('bits', 400, 240)));
    later(2800, () => { react(testItem('donation', 10, 3600)); testRequest(); });
  } else if (kind === 'gift') {
    react(testItem('gift', 20, 7200));
  } else if (kind === 'moments') {
    react(testItem('donation', 50, 18000));
    later(1600, () => react(testItem('gift', 20, 7200)));
    later(3200, () => testRequest());
  } else if (kind === 'promo') {
    $('#scc-spon').animate([{ borderColor: 'rgba(230,196,106,.8)' }, { borderColor: '' }], { duration: 2400 });
    toast('TEST · banda sponsorilor');
  } else if (kind === 'code') {
    toast('TEST · codul secret apare doar pe scena întreagă veche, cu cheie');
  }
}
let lastRehearsalN = -1;
function rehearsalEvents() {
  const last = data.rehearsal?.last;
  if (!rehearsing(data) || !last) { if (!data.rehearsal) lastRehearsalN = -1; return; }
  if (lastRehearsalN === -1) { lastRehearsalN = last.n; return; }
  if (last.n <= lastRehearsalN) return;
  lastRehearsalN = last.n;
  react(tickerItem({ id: -(100000 + last.n), kind: last.kind, tier: '1000', quantity: last.amount, currency: 'EUR', seconds_added: last.seconds, user_name: last.user, user_login: null }));
}

// ---- Data ---------------------------------------------------------------------------------
let bgUrl: string | null = null;
function drawBackground() {
  const url = data.scene?.bg ?? null;
  if (url === bgUrl) return;
  bgUrl = url;
  const el = $('[data-bg]');
  if (!url) { el.innerHTML = ''; root.classList.remove('has-bg'); return; }
  const img = new Image();
  img.alt = '';
  img.onload = () => { if (bgUrl === url) { el.replaceChildren(img); root.classList.add('has-bg'); } };
  img.src = url;
}
function drawAll() {
  rehearsalEvents();
  drawBackground();
  drawTimer();
  drawSponsors();
  drawTasks();
}
// Redrawn right as the clock's second changes, so it ticks like real seconds (src/lib/tick.ts).
secondTicker(Date.now, () => countdownTarget(view(data)), drawTimer);

if (demo) {
  void import('../demo/backend').then(({ DemoBackend }) => {
    const api = new DemoBackend();
    let first = true;
    let lastTest = api.state.overlayTest?.n ?? 0;
    const sync = () => {
      const ot = api.state.overlayTest;
      if (ot && ot.n > lastTest) { lastTest = ot.n; if (Date.now() - ot.at < 60_000) runTest(ot.kind); }
      data = api.toSiteData();
      queueEvents(api.state.events.filter((e) => lastId === null || e.id > lastId).reverse().map(tickerItem), first);
      drawAll();
      first = false;
    };
    api.subscribe(sync);
    sync();
    window.setInterval(sync, 2000);
    const names = ['kxtrin', 'vladutz97', 'andreiGG', 'Rares1337', 'ioana_plays'];
    const who = () => names[Math.floor(Math.random() * names.length)];
    (window as unknown as { __sc: unknown }).__sc = {
      sub: () => api.recordEvent('sub', who(), '1000'),
      bits: (n = 400) => api.recordEvent('bits', who(), null, n),
      gift: (n = 20) => api.recordEvent('gift', who(), '1000', n),
      donate: (n = 10) => api.recordEvent('donation', who(), null, n, 'EUR'),
      done: () => { const q = api.toSiteData().tasks?.queue[0]; if (q) api.rpc('mod_task_done', { p_id: q.id, p_done: true }); },
      /** The /mod buttons, on the demo backend: test('event' | 'gift' | 'moments' | 'promo' | 'code'), rehearsal('start' | 'donation' | 'stop' …). */
      test: (kind = 'event') => api.rpc('mod_overlay_test', { p_kind: kind }),
      rehearsal: (action = 'start', minutes?: number) => api.rpc('mod_rehearsal', { p_action: action, p_minutes: minutes ?? null }),
    };
  });
} else {
  lastId = carried().lastId ?? null;   // after its own reload: go on from the last event shown
  // Snow and ice only move while the source is on screen.
  selfUpdate(() => !!gain || toastBusy || (!document.hidden && (iceT !== iceTarget || P.some((f) => !f.amb))), () => ({ lastId }));
  void import('./live').then(({ Live }) => {
    const live = new Live(data, {
      onData(patch) {
        data = { ...data, ...patch };
        if (patch.ticker) {
          const newest = [...data.ticker].reverse();
          if (lastId === null) queueEvents(newest, true);
          else void live.feedSince(lastId).then((items) => queueEvents(items, false));
        }
        drawAll();
      },
      onMe() {},
      onTest(t) { if (Date.now() - Date.parse(t.at) < 60_000) runTest(t.kind); },
    }, { intervalMs: 3000, pollHidden: true });
    void live.start();
  });
}
drawAll();
