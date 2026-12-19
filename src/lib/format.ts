// Romanian formatting helpers.

export const pad = (n: number) => String(n).padStart(2, '0');
export const fmtInt = (n: number) => Math.round(n).toLocaleString('ro-RO');

/** "5 minute", "20 de minute", "1 minut" (Romanian puts "de" before 20+, except 101–119 etc.). */
export function count(n: number, one: string, many: string): string {
  if (n === 1) return `1 ${one}`;
  const r = n % 100;
  const de = n >= 20 && (r === 0 || r >= 20);
  return `${fmtInt(n)} ${de ? 'de ' : ''}${many}`;
}

/** Seconds added → "+5:00", "+2:30", "+1:00:00". */
export function plusTime(sec: number): string {
  const s = Math.max(0, Math.round(sec));
  const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), r = s % 60;
  return h > 0 ? `+${h}:${pad(m)}:${pad(r)}` : `+${m}:${pad(r)}`;
}

const dayMonth = new Intl.DateTimeFormat('ro-RO', { day: 'numeric', month: 'long', timeZone: 'Europe/Bucharest' });
/** "24 decembrie". */
export const dateRo = (ms: number) => dayMonth.format(new Date(ms));

const hourMin = new Intl.DateTimeFormat('ro-RO', { hour: '2-digit', minute: '2-digit', timeZone: 'Europe/Bucharest' });
/** "21:00" (Romanian time). */
export const timeRo = (ms: number) => hourMin.format(new Date(ms));

/** "azi", "mâine" or "24 decembrie", relative to now (Romanian time). */
export function dayRo(ms: number, now: number): string {
  if (dateRo(ms) === dateRo(now)) return 'azi';
  if (dateRo(ms) === dateRo(now + 86_400_000)) return 'mâine';
  return dateRo(ms);
}

/** "acum câteva secunde", "acum 3 min", "acum 2 ore". */
export function ago(ms: number, now: number): string {
  const s = Math.max(0, Math.floor((now - ms) / 1000));
  if (s < 60) return 'acum câteva secunde';
  const m = Math.floor(s / 60);
  if (m < 60) return `acum ${m} min`;
  const h = Math.floor(m / 60);
  if (h < 24) return `acum ${count(h, 'oră', 'ore')}`;
  return `acum ${count(Math.floor(h / 24), 'zi', 'zile')}`;
}

/** Seconds → "4 h 12 min", "35 min", "2 h". */
export function duration(sec: number): string {
  const m = Math.max(0, Math.round(sec / 60));
  const h = Math.floor(m / 60), r = m % 60;
  return h ? (r ? `${fmtInt(h)} h ${r} min` : `${fmtInt(h)} h`) : `${r} min`;
}

/** A Twitch title made readable: no emoji, no !commands or #tags, no "LIVE" shouting. */
export function cleanTitle(t: string | null): string {
  if (!t) return '';
  const parts = t
    .replace(/\p{Extended_Pictographic}|\uFE0F|\u200D/gu, '|')
    .split('|')
    .map((p) => p.split(/\s+/).filter((w) => w && !/^[!#@]/.test(w)).join(' ').trim())
    .filter((p) => p.length > 2 && !/^live\b/i.test(p));
  const out = parts[0] ?? '';
  return out.length > 90 ? out.slice(0, 88).trimEnd() + '…' : out;
}

/**
 * A link from the database (clip URLs typed on /mod) made safe for href:
 * only http(s) addresses, same-site paths and "#" pass; anything else
 * (javascript:, data:, vbscript:, //evil) becomes null, so no link is drawn.
 */
export function safeUrl(u: string | null | undefined): string | null {
  if (!u) return null;
  const s = String(u).trim();
  if (s === '#') return s;
  if (s.startsWith('/') && !s.startsWith('//') && !s.startsWith('/\\')) return s;
  return /^https?:\/\/[^\s]/i.test(s) && !/[\u0000-\u001f]/.test(s) ? s : null;
}

/** Sponsor names in their logo colour where written as text (owner, 16 Dec 2026): «ASUS ROG» / «ROG» red, «Baseus»
 *  yellow, «HyperX» red; colours sampled from each brand's own site (.b-rog, .b-baseus, .b-hyperx). Takes escaped text. */
export const brandColor = (escaped: string): string =>
  escaped
    .replace(/\b(?:ASUS )?ROG\b/g, (m) => `<span class="b-rog">${m}</span>`)
    .replace(/\bBaseus\b/gi, (m) => `<span class="b-baseus">${m}</span>`)
    .replace(/\bHyperX\b/gi, (m) => `<span class="b-hyperx">${m}</span>`);

export interface PrizeLink { t: string; u: string }
/** A prize with some of its words as links (raffles.links, migration 20270101240000): each link covers the first
 *  place its words appear. `fmt` formats the plain text (e.g. brandColor after escaping). */
export function prizeLinks(prize: string, links: PrizeLink[] | null | undefined, fmt: (escaped: string) => string = (x) => x): string {
  const esc = (t: string) => t.replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);
  const spans: { at: number; end: number; u: string }[] = [];
  for (const l of links ?? []) {
    const u = safeUrl(l.u);
    const at = l.t ? prize.indexOf(l.t) : -1;
    if (!u || at < 0 || spans.some((x) => at < x.end && at + l.t.length > x.at)) continue;
    spans.push({ at, end: at + l.t.length, u });
  }
  spans.sort((a, b) => a.at - b.at);
  let out = '', i = 0;
  for (const x of spans) {
    out += fmt(esc(prize.slice(i, x.at))) + `<a class="in-link" href="${esc(x.u)}">${fmt(esc(prize.slice(x.at, x.end)))}</a>`;
    i = x.end;
  }
  return out + fmt(esc(prize.slice(i)));
}

/** Clock digits, each in a same-width box (.dg): Barlow Condensed has no fixed-width figures
 *  («1» is .29em, «4» .51em), so plain text shifts sideways at every second. */
export const monoDigits = (s: string): string => s.replace(/[&<>"]/g, '').replace(/\d/g, (d) => `<span class="dg">${d}</span>`);
