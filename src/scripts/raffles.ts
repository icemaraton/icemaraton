// «Joacă» → Tombole, per viewer (owner, 16 Dec 2026: «for each individual, where they have entries and how many…
// we hide others»). One card per raffle with its own list: prize, sponsor, state, the ways in, and totals
// (people; no names; the chances total was taken off on 20 Dec 2026, owner). A viewer logged in with Twitch sees their own chances on each card, split by
// where they came from (channel points or Discord, wheel tickets, outside list, secret codes).
// Public totals: public.raffle_lists (cached 15 s, migrations 20270101180000/190000); own entries:
// public.my_raffles(). Loads when «Joacă» or «Comunitatea» comes near the screen, then every 20 s while one is on
// screen. Also fills the «Tombola Legendelor» line under Top viewers.

import { site } from '../data/site';
import { fmtInt, brandColor, prizeLinks, type PrizeLink } from '../lib/format';

interface Raffle {
  id: number; prize: string; sponsor: string | null; pinned: string | null; rule: string; cost: number | null;
  links?: PrizeLink[];
  open: boolean; atStart: boolean; wheel: boolean; external: boolean; winners: string[]; people: number; chances: number;
}
interface Mine { id: number; tw: number; wheel: number; ext: number; leg?: number; cats?: string[]; codes?: number; can: boolean; won: boolean }
/** «Tombola Legendelor» (owner, 16 Dec 2026): top 5 of each top, one chance per place. */
const LEGENDS: [string, string][] = [['donated', 'Top 5 donatori'], ['gifts', 'Top 5 subs dăruite'], ['bits', 'Top 5 biți'], ['hours', 'Top 5 viewers']];

const panel = document.getElementById('tombole');
const box = panel?.querySelector<HTMLElement>('[data-raffles]');
const demo = new URLSearchParams(location.search).has('demo');

let raffles: Raffle[] = [];
let version: string | null = null;
let mine = new Map<number, Mine>();
let loggedIn = false;
let visible = false;
let timer: number | undefined;

const esc = (s: string) => s.replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);
const chances = (n: number) => (n === 1 ? 'șansă' : 'șanse');

/** The Supabase session token the page keeps in localStorage (the app's client refreshes it). */
function token(): string | null {
  try {
    const key = Object.keys(localStorage).find((k) => k.startsWith('sb-') && k.endsWith('-auth-token'));
    const s = key ? JSON.parse(localStorage.getItem(key) ?? 'null') : null;
    return s?.access_token && (!s.expires_at || s.expires_at * 1000 > Date.now()) ? s.access_token : null;
  } catch { return null; }
}

async function rpc<T>(fn: string, args: Record<string, unknown>, auth: string | null = null): Promise<T | null> {
  try {
    const r = await fetch(`${site.supabase.url}/rest/v1/rpc/${fn}`, {
      method: 'POST',
      headers: { apikey: site.supabase.publishableKey, 'Content-Type': 'application/json', ...(auth ? { Authorization: `Bearer ${auth}` } : {}) },
      body: JSON.stringify(args),
    });
    return r.ok ? ((await r.json()) as T) : null;
  } catch { return null; }
}

async function refresh() {
  if (demo) {
    const { DemoBackend } = await import('../demo/backend');
    const d = new DemoBackend();
    raffles = (d.rpc('raffle_lists', {}) as { raffles: Raffle[] }).raffles;
    mine = new Map((loggedIn ? (d.rpc('my_raffles', {}) as Mine[]) : []).map((m) => [m.id, m]));
    render();
    return;
  }
  let changed = false;
  const got = await rpc<{ v: string; raffles?: Raffle[] }>('raffle_lists', { p_v: version });
  if (got?.raffles && got.v !== version) { version = got.v; raffles = got.raffles; changed = true; }
  const t = loggedIn ? token() : null;
  if (t) {
    const m = await rpc<Mine[]>('my_raffles', {}, t);
    if (m) {
      const next = new Map(m.map((x) => [x.id, x]));
      if (JSON.stringify([...next]) !== JSON.stringify([...mine])) { mine = next; changed = true; }
    }
  } else if (mine.size) { mine = new Map(); changed = true; }
  if (changed) render();
}

interface Way { label: string; n: number; href?: string; pre?: string; /** Grey words after the link (owner, 20 Dec 2026: where the rules are on Elodoku). */ post?: string }
/** The outside list: Elodoku.com's homepage (owner, 20 Dec 2026; was /events from 18 Dec); label «Elodoku.com»; tagged like the sponsor links. */
const ELODOKU = 'https://elodoku.com/?utm_source=icemanlucky.ro&utm_medium=subathon&utm_campaign=icemaraton';
function ways(r: Raffle, m: Mine | undefined): Way[] {
  const w: Way[] = [];
  if (r.rule === 'points') w.push({ label: `Puncte de canal${r.cost != null ? ` · ${fmtInt(r.cost)}` : ''}`, n: m?.tw ?? 0 });
  if (r.rule === 'discord') w.push({ label: 'Discord', n: m?.tw ?? 0 });
  if (r.rule === 'legends') for (const [k, label] of LEGENDS) w.push({ label, n: m?.cats?.includes(k) ? 1 : 0 });
  // The code raffle (migration 20270101360000): one chance per code typed since the last draw.
  if (r.rule === 'codes') w.push({ label: `Cod secret${r.sponsor ? ` ${r.sponsor}` : ''} pe stream`, n: m?.codes ?? 0 });
  if (r.wheel || (m?.wheel ?? 0) > 0) w.push({ label: 'Bilet de la Roată', n: m?.wheel ?? 0 });
  if (r.external || (m?.ext ?? 0) > 0) w.push({ pre: 'Extra șansă cu ', label: 'Elodoku.com', post: ' (La categoria Events pe site se găsesc regulile)', n: m?.ext ?? 0, href: ELODOKU });
  return w;
}

function state(r: Raffle): string {
  // The code raffle never closes; the streamer draws when he wants (owner, 20 Dec 2026: not «Tragere zilnică»).
  if (r.rule === 'codes') return '<span class="rf-state on">Înscrieri deschise</span>';
  if (r.winners.length) return '<span class="rf-state won">Tras la sorți</span>';
  if (!r.open) return '<span class="rf-state">Înscrieri închise</span>';
  if (r.atStart) return '<span class="rf-state">De la start</span>';
  return '<span class="rf-state on">Înscrieri deschise</span>';
}

function card(r: Raffle): string {
  const m = loggedIn ? mine.get(r.id) : undefined;
  const total = m ? m.tw + m.wheel + m.ext + (m.leg ?? 0) + (m.codes ?? 0) : 0;
  const name = (w: Way) => (w.href ? `<span>${esc(w.pre ?? '')}<a class="rf-link" href="${esc(w.href)}" target="_blank" rel="noopener">${esc(w.label)}</a>${w.post ? `<small class="rf-post">${esc(w.post)}</small>` : ''}</span>` : `<span>${esc(w.label)}</span>`);
  const list = ways(r, m).map((w) => loggedIn
    ? `<li${w.n ? ' class="has"' : ''}>${name(w)}<b>${fmtInt(w.n)}</b></li>`
    : `<li>${name(w)}</li>`).join('');
  // Each card shows only how many entered and the viewer's own chances (owner, 20 Dec 2026: the total of chances
  // and the share of the draw were confusing).
  let me = '';
  if (loggedIn) {
    if (m?.won) me = '<p class="rf-big won"><strong>Ai câștigat</strong></p>';
    else if (total && m && !m.can) me = `<p class="rf-big"><strong>${fmtInt(total)}</strong><span>${chances(total)}</span></p><p class="rf-note">Nu poți câștiga la tombola asta.</p>`;
    else if (total) me = `<p class="rf-big"><strong>${fmtInt(total)}</strong><span>${chances(total)}</span></p>`;
    else me = '<p class="rf-big zero"><strong>0</strong><span>șanse</span></p>';
  }
  const winners = !r.winners.length ? ''
    : r.rule === 'codes' ? `<p class="rf-win">Ultimul câștigător: <b>${esc(r.winners[r.winners.length - 1])}</b></p>`
    : `<p class="rf-win">${r.winners.length === 1 ? 'Câștigător' : 'Câștigători'}: <b>${r.winners.map(esc).join(', ')}</b></p>`;
  return `<article class="rf-card${r.pinned === 'main' ? ' main' : ''}${total ? ' in' : ''}" aria-labelledby="rf-p${r.id}">
    <div class="rf-head">${state(r)}</div>
    <h4 id="rf-p${r.id}" class="rf-prize">${prizeLinks(r.prize, r.links)}</h4>
    ${r.sponsor ? `<p class="rf-by">de la <b>${brandColor(esc(r.sponsor))}</b></p>` : ''}
    ${me}
    ${list ? `<ul class="rf-ways${loggedIn ? '' : ' plain'}" aria-label="${loggedIn ? 'Șansele tale' : 'Cum intri'}">${list}</ul>` : ''}
    ${winners}
    <p class="rf-tot"><span>${fmtInt(r.people)} ${r.people === 1 ? 'înscris' : 'înscriși'}</span></p>
  </article>`;
}

/** The line under Top viewers: which prize the Legende tops and Top viewers play for. */
function legendLine() {
  const el = document.querySelector<HTMLElement>('[data-legend-raffle]');
  if (!el) return;
  const r = raffles.find((x) => x.rule === 'legends');
  el.hidden = !r;
  if (r) el.innerHTML = `<span class="lg-r-tag">Tombola Legendelor</span> <span class="lg-r-prize">${prizeLinks(r.prize, r.links, brandColor)}</span> <a class="rf-link lg-r-link" href="#tombole">Șansele tale</a>`;
}

function render() {
  legendLine();
  if (!panel || !box) return;
  panel.hidden = raffles.length === 0;
  const lead = loggedIn ? ''
    : '<div class="rf-login"><p>Conectează-te ca să-ți vezi șansele.</p><button type="button" class="btn-twitch" data-action="login">Conectează-te cu Twitch</button></div>';
  box.innerHTML = `${lead}<div class="rf-grid">${raffles.map(card).join('')}</div>`;
}

if (panel && box) {
  window.addEventListener('ice:me', (e) => {
    const was = loggedIn;
    loggedIn = !!(e as CustomEvent).detail;
    if (was !== loggedIn) { mine = new Map(); render(); if (visible) void refresh(); }
  });
  const tick = () => {
    clearInterval(timer);
    if (visible && document.visibilityState === 'visible') timer = window.setInterval(() => void refresh(), 20_000);
  };
  // «Joacă» (the cards) and «Comunitatea» (the Legende line); the panel itself is hidden until there is a raffle.
  const near = new Set<Element>();
  const io = new IntersectionObserver((entries) => {
    for (const x of entries) { if (x.isIntersecting) near.add(x.target); else near.delete(x.target); }
    visible = near.size > 0;
    if (visible) void refresh();
    tick();
  }, { rootMargin: '400px 0px' });
  io.observe(panel.closest('section') ?? panel);
  const legendsSec = document.getElementById('comunitate');
  if (legendsSec) io.observe(legendsSec);
  document.addEventListener('visibilitychange', () => { if (visible && document.visibilityState === 'visible') void refresh(); tick(); });
}
