// The wheel's periods, Romania time: 12 hours (00–12, 12–24) from 21 Dec 2026 00:00 (owner, 20 Dec 2026:
// 6 was too frequent); before that 6 hours (00–06, 06–12, 12–18, 18–24; owner, 14 Dec 2026).
// 2 hours in chat within one period = 1 spin, kept until used. The database decides
// (private.wheel_period, wheel_status, spin); this is for labels and the demo only.

export const WHEEL_NEED = 120;
/** 21 Dec 2026 00:00 Romania time: 12-hour periods from here on (private.wheel_period, migration 20270101500000). */
const WHEEL_12H_FROM = Date.parse('2026-12-21T00:00:00+02:00');

const fmt = new Intl.DateTimeFormat('en-GB', {
  timeZone: 'Europe/Bucharest', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hourCycle: 'h23',
});

/** The period `now` falls in: a key (for the demo), its end hour as «12:00», and the minutes left in it. */
export function wheelPeriod(now: number): { key: string; ends: string; minutesLeft: number } {
  const p = Object.fromEntries(fmt.formatToParts(now).map((x) => [x.type, x.value]));
  const h = Number(p.hour) % 24, m = Number(p.minute);
  const span = now >= WHEEL_12H_FROM ? 12 : 6;
  const from = Math.floor(h / span) * span;
  return {
    key: `${p.year}-${p.month}-${p.day}T${from}`,
    ends: `${String((from + span) % 24).padStart(2, '0')}:00`,
    minutesLeft: (from + span - h) * 60 - m,
  };
}
