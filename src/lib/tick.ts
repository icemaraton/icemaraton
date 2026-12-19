import type { SiteData } from '../data/types';

/** The moment the countdown counts towards: the end while live, the start while upcoming. */
export function countdownTarget(d: Pick<SiteData, 'status' | 'startsAt' | 'endsAt'>): number | null {
  if (d.status === 'live') return d.endsAt;
  if (d.status === 'upcoming') return d.startsAt;
  return null;
}

/**
 * Calls `fn` right after each moment the countdown shows a new second, so the seconds change
 * exactly 1 s apart and never repeat or skip (owner, 19 Dec 2026: the clock «isn't ticking like
 * real seconds»). A plain setInterval runs at its own phase: when the end time's fraction of a
 * second sits close to it, a second shows twice and the next one is skipped. The countdown
 * (target − now, floored to seconds) changes whenever (target − now) crosses a whole second, so
 * the next tick is (target − now) mod 1000 ms away; the target is read again at every tick, so
 * time added (a new end) re-locks within a second. Without a target, on the whole seconds of now.
 */
export function secondTicker(now: () => number, target: () => number | null, fn: () => void): void {
  const LATE = 12; // land just after the change, never just before it
  const next = () => {
    const g = target() ?? 0;
    const left = (((g - now()) % 1000) + 1000) % 1000;
    window.setTimeout(() => { fn(); next(); }, (left === 0 ? 1000 : left) + LATE);
  };
  next(); // the caller draws the first frame itself
}
