// Sponsors from /mod (public_state part 'sponsors'), drawn into the same markup as
// Hero.astro / PartnerRow.astro / PartnerWall.astro. Until moderators set them up, the page
// keeps the static list from src/data/site.ts. Every slot stays visible, empty ones as «LOGO»
// (owner, 23 Nov: sponsors and viewers should see every place there is).
import type { Sponsor } from '../data/types';
import { brandColor } from './format';

/** Three Sponsori (owner, 16 Dec 2026: «there will be only 3 sponsors»; was 4). */
export const PARTNER_SLOTS = 3;
export const SUPPORTER_SLOTS = 6;

const esc = (t: unknown) => String(t ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);
const cond = "'Barlow Condensed', sans-serif";

/** The sponsors to show now, on the site or on the overlay (flag + visibility window). */
export function visibleSponsors(list: Sponsor[] | null | undefined, now: number, where: 'site' | 'overlay'): Sponsor[] {
  return (list ?? []).filter((s) => s[where] && (s.from === null || s.from <= now) && (s.until === null || s.until > now));
}

const track = (s: Sponsor) => (s.url ? ` data-track="${esc(s.name)}|click"` : '');
const href = (s: Sponsor | null, fallback = '#') => esc(s?.url ?? fallback);

/** The Sponsori's logos under the title (tier 'partner'; no label). */
export function sponsorLineHtml(list: Sponsor[]): string {
  const partners = list.filter((s) => s.tier === 'partner');
  const slots = [...partners, ...Array.from({ length: Math.max(0, PARTNER_SLOTS - partners.length) }, () => null)];
  const row = `<div class="title-partners"><ul class="tp-list" aria-label="Sponsori">${slots.map((p) => `<li>${p
    ? `<a class="tp" href="${href(p)}"${track(p)} title="${esc(p.role ? `${p.name} · ${p.role}` : p.name)}">${p.logo ? `<img src="${esc(p.logo)}" alt="${esc(p.name)}" height="40" />` : `<span class="tp-empty"><span class="sr-only">${esc(p.name)}</span><span aria-hidden="true">${esc(p.name.toUpperCase())}</span></span>`}</a>`
    : '<span class="tp"><span class="tp-empty"><span class="sr-only">Sponsor</span><span aria-hidden="true">LOGO</span></span></span>'}</li>`).join('')}</ul></div>`;
  return `<div>${row}</div>`;
}

/** The wall: Sponsori (tier 'partner'), then Parteneri (tier 'supporter'), only when there is at least one
 * partner (owner, 14 Dec 2026: none signed, so the row is gone; it comes back when one is added on /mod). */
export function partnerWallHtml(list: Sponsor[]): string {
  const partners = list.filter((s) => s.tier === 'partner');
  const supporters = list.filter((s) => s.tier === 'supporter');
  const pSlots = [...partners, ...Array.from({ length: Math.max(0, PARTNER_SLOTS - partners.length) }, () => null)];
  const sSlots = [...supporters, ...Array.from({ length: Math.max(0, SUPPORTER_SLOTS - supporters.length) }, () => null)];
  const tileStyle = 'height: 56px; display: grid; place-items: center; background: #090C11; border: 1px solid #1C2230';
  return `<div class="pw-grid">
    ${pSlots.map((p) => p ? `<a class="pw-tile ptile" href="${href(p)}"${track(p)}>
        ${p.logo ? `<span class="pw-logo"><img src="${esc(p.logo)}" alt="${esc(p.name)}" loading="lazy" decoding="async" style="max-width: min(80%, 180px); max-height: 44px; object-fit: contain" /></span>` : '<span class="pw-logo pw-empty">LOGO</span>'}
        ${p.cta ? `<span class="pw-cta">${brandColor(esc(p.cta))}</span>` : `<span class="pw-meta"><strong>${esc(p.name)}</strong><span>${esc(p.role ?? '')}</span></span>`}
      </a>` : `<span class="pw-tile ptile"><span class="pw-logo pw-empty">LOGO</span><span class="pw-meta"><strong>Sponsor</strong><span></span></span></span>`).join('')}
  </div>
  ${supporters.length ? `<p class="pw-sub">Parteneri</p>
  <div class="stiles">${sSlots.map((s) => s
    ? (s.logo
      ? `<a class="ptile" href="${href(s)}"${track(s)} style="${tileStyle}"><img src="${esc(s.logo)}" alt="${esc(s.name)}" loading="lazy" decoding="async" style="max-width: 80%; max-height: 36px; object-fit: contain" /></a>`
      : `<a class="ptile" href="${href(s)}"${track(s)} style="${tileStyle}; font-family: ${cond}; font-weight: 800; font-size: 12px; letter-spacing: 0.1em; color: #AEB8C7; text-decoration: none">${esc(s.name.toUpperCase())}</a>`)
    : `<span class="ptile" style="${tileStyle}; font-family: ${cond}; font-weight: 800; font-size: 12px; letter-spacing: 0.1em; color: #7D8899">LOGO</span>`).join('')}</div>` : ''}`;
}

/** A string that changes when anything shown changes (to redraw only then). */
export const sponsorKey = (list: Sponsor[]) => JSON.stringify(list.map((s) => [s.id, s.name, s.logo, s.url, s.role, s.tier, s.cta ?? null]));
