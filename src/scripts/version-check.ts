// /mod stays open for days and only its data refreshes, so an old tab keeps running old code
// (owner, 19 Dec 2026: fixed raffles looked gone in a tab from before 16 Dec). Every 2 minutes, and
// when the tab comes back into view, read this page's HTML fresh and compare its module scripts
// with the ones this tab runs. After a deploy they differ: the page reloads by itself as soon as
// `safe()` says nothing would be lost (owner, 20 Dec 2026: «I should not press anything»); until then
// a bar «Versiune nouă.» + «Reîncarcă» shows and it keeps trying every 5 s. Without `safe` only the bar.
// Only on a built site (/_astro/ files), never in dev.

const scriptsIn = (html: string): string =>
  [...html.matchAll(/<script[^>]*type="module"[^>]*src="([^"]+)"/g)].map((m) => m[1]).sort().join('|');

export function watchVersion(every = 120_000, safe?: () => boolean): void {
  const mine = [...document.querySelectorAll<HTMLScriptElement>('script[type="module"][src]')]
    .map((s) => new URL(s.src, location.href).pathname).sort().join('|');
  if (!mine.includes('/_astro/')) return;
  let shown = false;
  let busy = false;
  const check = async () => {
    if (shown || busy || document.visibilityState !== 'visible') return;
    busy = true;
    try {
      const res = await fetch(location.pathname, { cache: 'no-store', credentials: 'same-origin' });
      if (!res.ok) return;
      const now = scriptsIn(await res.text());
      if (now && now !== mine) found();
    } catch { /* offline or mid-deploy: try again next time */ } finally { busy = false; }
  };
  const found = () => {
    if (safe?.()) { location.reload(); return; }
    show();
    if (safe) window.setInterval(() => { if (safe()) location.reload(); }, 5_000);
  };
  const show = () => {
    shown = true;
    clearInterval(timer);
    const bar = document.createElement('div');
    bar.className = 'ver-bar';
    bar.setAttribute('role', 'status');
    bar.innerHTML = '<span>Versiune nouă.</span><button type="button" class="btn-primary">Reîncarcă</button>';
    bar.querySelector('button')!.addEventListener('click', () => location.reload());
    document.body.append(bar);
  };
  const timer = window.setInterval(() => void check(), every);
  document.addEventListener('visibilitychange', () => void check());
}
