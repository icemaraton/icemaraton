// The wheel (owner, 20 Dec 2026): each viewer's own 12 hours. A watch-time spin is ready with at least
// 2 hours in chat since the viewer's last watch-time spin, and no earlier than 12 hours after it (never
// spun: 2 hours, no wait); one held at most. Bonus spins from codes come on top. The database decides
// (private.wheel_cycle, wheel_saved, wheel_status, spin; migration 20270101510000); this is for labels and the demo.

export const WHEEL_NEED = 120;
export const WHEEL_GAP_MS = 12 * 3600_000;

const hm = new Intl.DateTimeFormat('en-GB', { timeZone: 'Europe/Bucharest', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' });
const day = new Intl.DateTimeFormat('en-CA', { timeZone: 'Europe/Bucharest', year: 'numeric', month: '2-digit', day: '2-digit' });

/** «la 03:00» today, «mâine la 03:00» tomorrow (Romania time). */
export function wheelWhen(at: number, now: number): string {
  const d = (t: number) => Date.parse(`${day.format(t)}T00:00:00Z`);
  const days = Math.round((d(at) - d(now)) / 86_400_000);
  return `${days === 1 ? 'mâine ' : ''}la ${hm.format(at)}`;
}
