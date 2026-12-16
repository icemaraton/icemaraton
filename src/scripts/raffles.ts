// Public raffle lists in «Joacă» → Tombole (owner, 16 Dec 2026: «so each viewer can see exactly that they are
// registered and not call rigged raffle»). One tab per raffle that has its own list; each person with their
// chances, exactly the rows the draw picks from (public.raffle_lists, migration 20270101180000, cached 15 s).
// Loads when «Joacă» comes near the screen, then every 20 s while it is visible and the tab is in front;
// the server answers with only the version when nothing changed. A logged-in viewer sees their own line.

import { site } from '../data/site';
import { fmtInt } from '../lib/format';

interface Row { n: string; c: number }
interface Raffle {
  id: number; prize: string; sponsor: string | null; pinned: string | null; rule: string; cost: number | null;
  open: boolean; atStart: boolean; wheel: boolean; external: boolean; winners: string[]; list: Row[];
}

const panel = document.getElementById('tombole');
const box = panel?.querySelector<HTMLElement>('[data-raffles]');
const demo = new URLSearchParams(location.search).has('demo');
const SHOWN = 300;

let raffles: Raffle[] = [];
let version: string | null = null;
let selected: number | null = null;
let query = '';
let me: { name: string; login: string | null } | null = null;
let visible = false;
let timer: number | undefined;

const esc = (s: string) => s.replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);
const plural = (n: number, one: string, many: string) => `${fmtInt(n)} ${n === 1 ? one : many}`;

async function fetchLists(): Promise<{ v: string; raffles?: Raffle[] } | null> {
  if (demo) {
    const { DemoBackend } = await import('../demo/backend');
    return new DemoBackend().rpc('raffle_lists', {}) as { v: string; raffles: Raffle[] };
  }
  try {
    const r = await fetch(`${site.supabase.url}/rest/v1/rpc/raffle_lists`, {
      method: 'POST',
      headers: { apikey: site.supabase.publishableKey, 'Content-Type': 'application/json' },
      body: JSON.stringify({ p_v: version }),
    });
    return r.ok ? await r.json() : null;
  } catch { return null; }
}

async function refresh() {
  const got = await fetchLists();
  if (!got) return;
  if (got.raffles && got.v !== version) {
    version = got.v;
    raffles = got.raffles;
    if (!raffles.some((r) => r.id === selected)) selected = raffles[0]?.id ?? null;
    render();
  }
}

function isMe(row: Row) {
  if (!me) return false;
  const n = row.n.toLowerCase();
  return n === me.name.toLowerCase() || (!!me.login && n === me.login.toLowerCase());
}

function state(r: Raffle): string {
  if (r.winners.length) return `<span class="rf-state won">${r.winners.length === 1 ? 'Câștigător' : 'Câștigători'}: ${r.winners.map(esc).join(', ')}</span>`;
  if (!r.open) return '<span class="rf-state">Înscrieri închise</span>';
  if (r.atStart) return '<span class="rf-state">De la start</span>';
  return '<span class="rf-state on">Înscrieri deschise</span>';
}

function ways(r: Raffle): string {
  const w: string[] = [];
  if (r.rule === 'points') w.push(`Puncte de canal${r.cost != null ? ` · ${fmtInt(r.cost)}` : ''}`);
  if (r.rule === 'discord') w.push('Discord');
  if (r.wheel) w.push('Roata');
  if (r.external) w.push('Listă externă');
  return w.map((x) => `<span class="rf-way">${esc(x)}</span>`).join('');
}

function listHtml(r: Raffle): string {
  const q = query.trim().toLowerCase();
  const hit = q ? r.list.filter((x) => x.n.toLowerCase().includes(q)) : r.list;
  if (!hit.length) return `<p class="rf-empty">${q ? 'Niciun nume găsit.' : 'Nimeni încă.'}</p>`;
  const rows = hit.slice(0, SHOWN).map((x) => `<li${isMe(x) ? ' class="me"' : ''}><span class="rf-n">${esc(x.n)}</span><span class="rf-c" aria-label="${plural(x.c, 'șansă', 'șanse')}">×${fmtInt(x.c)}</span></li>`).join('');
  const more = hit.length > SHOWN ? `<p class="rf-empty">Încă ${fmtInt(hit.length - SHOWN)}. Caută-ți numele.</p>` : '';
  return `<ol class="rf-names">${rows}</ol>${more}`;
}

function meHtml(r: Raffle): string {
  if (!me) return '';
  const mine = r.list.find(isMe);
  return mine ? `<p class="rf-me">Ești pe listă cu <strong>${plural(mine.c, 'șansă', 'șanse')}</strong>.</p>`
    : '<p class="rf-me off">Nu ești pe listă.</p>';
}

function render() {
  if (!panel || !box) return;
  panel.hidden = raffles.length === 0;
  const r = raffles.find((x) => x.id === selected);
  if (!r) { box.innerHTML = ''; return; }
  const chances = r.list.reduce((t, x) => t + x.c, 0);
  const tabs = raffles.length > 1 ? `<div class="rf-tabs" role="tablist" aria-label="Tombole">${raffles.map((x) =>
    `<button type="button" role="tab" class="rf-tab" data-rf="${x.id}" aria-selected="${x.id === r.id}" aria-controls="rf-body">${esc(x.prize)}</button>`).join('')}</div>` : '';
  const had = document.activeElement?.id === 'rf-q';
  box.innerHTML = `${tabs}
    <div id="rf-body" class="rf-body" role="tabpanel">
      <div class="rf-head">
        <div class="rf-title">
          <p class="rf-prize">${esc(r.prize)}</p>
          ${r.sponsor ? `<p class="rf-by">de la ${esc(r.sponsor)}</p>` : ''}
          <p class="rf-ways">${ways(r)}${state(r)}</p>
        </div>
        <div class="rf-stats">
          <p><strong>${fmtInt(r.list.length)}</strong><span>${r.list.length === 1 ? 'înscris' : 'înscriși'}</span></p>
          <p><strong>${fmtInt(chances)}</strong><span>${chances === 1 ? 'șansă' : 'șanse'}</span></p>
        </div>
      </div>
      ${meHtml(r)}
      <label class="sr-only" for="rf-q">Caută un nume</label>
      <input id="rf-q" class="field rf-q" type="search" maxlength="40" autocomplete="off" placeholder="Caută-ți numele" value="${esc(query)}">
      <div class="rf-list" data-rf-list>${listHtml(r)}</div>
    </div>`;
  if (had) { const q = document.getElementById('rf-q') as HTMLInputElement | null; q?.focus(); q?.setSelectionRange(query.length, query.length); }
}

if (panel && box) {
  box.addEventListener('click', (e) => {
    const t = (e.target as HTMLElement).closest<HTMLElement>('[data-rf]');
    if (!t) return;
    selected = Number(t.dataset.rf);
    query = '';
    render();
  });
  box.addEventListener('keydown', (e) => {
    const t = (e.target as HTMLElement).closest<HTMLElement>('[data-rf]');
    if (!t || (e.key !== 'ArrowRight' && e.key !== 'ArrowLeft')) return;
    const i = raffles.findIndex((x) => x.id === selected);
    const next = raffles[(i + (e.key === 'ArrowRight' ? 1 : raffles.length - 1)) % raffles.length];
    selected = next.id; query = ''; render();
    box.querySelector<HTMLElement>(`[data-rf="${next.id}"]`)?.focus();
  });
  box.addEventListener('input', (e) => {
    const el = e.target as HTMLInputElement;
    if (el.id !== 'rf-q') return;
    query = el.value;
    const r = raffles.find((x) => x.id === selected);
    const list = box.querySelector<HTMLElement>('[data-rf-list]');
    if (r && list) list.innerHTML = listHtml(r);
  });
  window.addEventListener('ice:me', (e) => {
    me = (e as CustomEvent).detail ?? null;
    render();
  });
  const tick = () => {
    clearInterval(timer);
    if (visible && document.visibilityState === 'visible') timer = window.setInterval(() => void refresh(), 20_000);
  };
  new IntersectionObserver((entries) => {
    visible = entries.some((x) => x.isIntersecting);
    if (visible) void refresh();
    tick();
  }, { rootMargin: '400px 0px' }).observe(panel.closest('section') ?? panel);   // the panel itself is hidden until there is a list
  document.addEventListener('visibilitychange', () => { if (visible && document.visibilityState === 'visible') void refresh(); tick(); });
}
