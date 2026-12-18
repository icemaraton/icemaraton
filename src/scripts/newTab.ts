// Every link that leaves the site opens in a new tab (owner, 14 Dec 2026; /mod too since 18 Dec 2026). Links inside the site (the
// menu's #anchors, /sponsori, …) stay in the same tab. Done on click, so it also covers links drawn
// later by the live page (sponsors, clips) without touching each place that makes one.
function leavesSite(a: HTMLAnchorElement): boolean {
  try {
    const u = new URL(a.href, location.href);
    return (u.protocol === 'http:' || u.protocol === 'https:') && u.origin !== location.origin;
  } catch { return false; }
}
document.addEventListener('click', (e) => {
  const a = (e.target as Element | null)?.closest?.('a[href]') as HTMLAnchorElement | null;
  if (!a || a.target || !leavesSite(a)) return;
  a.target = '_blank';
  if (!/\bnoopener\b/.test(a.rel)) a.rel = `${a.rel} noopener`.trim();
}, true);
export {};
