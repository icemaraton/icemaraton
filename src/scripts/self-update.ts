// The OBS widgets update themselves after a deploy (owner, 26 Dec 2026: the streamer shouldn't have to refresh
// each source). The page carries its version (<meta name="overlay-version">: a fingerprint of the built page, so it
// changes only when the overlay itself changed; astro.config.mjs). About every 2 minutes the widget reads its own page
// fresh; the same new version twice in a row, 20 s apart (a deploy takes a moment to reach every Cloudflare
// location), and it reloads once nothing has been playing for 5 s (`busy`: draws, alerts, codes, «timp adăugat»).
// `carry` hands a few things to the reloaded page (last event shown, secret codes already shown), so nothing is
// missed or shown twice. Never in dev or ?demo. The address isn't sent anywhere (it can hold ?key=).

const CARRY = 'ovCarry';
const TRIED = 'ovTried';
const EVERY = 120_000;
const CONFIRM = 20_000;
const QUIET = 5_000;
/** Reloaded for this version and still the old page: leave it alone this long before trying again. */
const RETRY = 10 * 60_000;

const read = (key: string) => { try { return JSON.parse(sessionStorage.getItem(key) ?? 'null'); } catch { return null; } };
const write = (key: string, v: unknown) => { try { sessionStorage.setItem(key, JSON.stringify(v)); return true; } catch { return false; } };

export interface Carry { lastId?: number | null; codes?: string[] }

/** What the page left behind when it reloaded itself (only right after that, and only once). */
export function carried(): Carry {
  const c = read(CARRY);
  try { sessionStorage.removeItem(CARRY); } catch { /* no storage */ }
  return c && Date.now() - c.at < 60_000 ? c : {};
}

export const versionIn = (html: string): string => html.match(/<meta name="overlay-version" content="([0-9a-f]+)"/)?.[1] ?? '';

export function selfUpdate(busy: () => boolean = () => false, carry: () => Carry = () => ({})): void {
  const mine = document.querySelector<HTMLMetaElement>('meta[name="overlay-version"]')?.content ?? '';
  if (!/^[0-9a-f]+$/.test(mine) || new URLSearchParams(location.search).has('demo')) return;
  let seen = '';

  const next = (ms: number) => window.setTimeout(() => void check(), ms);
  async function check() {
    let now = '';
    try {
      const res = await fetch(location.pathname, { cache: 'no-store', credentials: 'same-origin' });
      if (res.ok) now = versionIn(await res.text());
    } catch { /* offline: next time */ }
    const tried = read(TRIED);
    if (!now || now === mine || (tried?.to === now && Date.now() - tried.at < RETRY)) { seen = ''; next(EVERY); return; }
    if (seen !== now) { seen = now; next(CONFIRM); return; }
    whenQuiet(now);
  }
  function whenQuiet(to: string) {
    let since = 0;
    const timer = window.setInterval(() => {
      if (busy()) { since = 0; return; }
      since ||= Date.now();
      if (Date.now() - since < QUIET) return;
      window.clearInterval(timer);
      // Without storage a page that comes back old would reload for ever: then leave it as it is.
      if (!write(TRIED, { to, at: Date.now() })) return;
      write(CARRY, { ...carry(), at: Date.now() });
      location.reload();
    }, 1000);
  }
  // Not all sources in the same second.
  next(EVERY * (0.5 + Math.random() * 0.5));
}
