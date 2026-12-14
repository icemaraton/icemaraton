// The wheel's 6-hour periods: 00–06, 06–12, 12–18, 18–24, Romania time (owner, 14 Dec 2026).
// 2 hours in chat within one period = 1 spin, kept until used. The database decides
// (private.wheel_period, wheel_status, spin); this is for labels and the demo only.

export const WHEEL_NEED = 120;

const fmt = new Intl.DateTimeFormat('en-GB', {
  timeZone: 'Europe/Bucharest', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hourCycle: 'h23',
});

/** The period `now` falls in: a key (for the demo), its end hour as «12:00», and the minutes left in it. */
export function wheelPeriod(now: number): { key: string; ends: string; minutesLeft: number } {
  const p = Object.fromEntries(fmt.formatToParts(now).map((x) => [x.type, x.value]));
  const h = Number(p.hour) % 24, m = Number(p.minute);
  const from = Math.floor(h / 6) * 6;
  return {
    key: `${p.year}-${p.month}-${p.day}T${from}`,
    ends: `${String((from + 6) % 24).padStart(2, '0')}:00`,
    minutesLeft: (from + 6 - h) * 60 - m,
  };
}
