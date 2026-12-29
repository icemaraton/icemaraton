// TipeeeStream donations → time on the clock: the part without network, so npm test covers it.
// 29 Dec 2026: a donor whose name is only digits arrives as a number, not text; `.trim()` on it threw and, as
// donations are read oldest first, that one donation kept every later one off the clock for hours. So: every
// field is turned into text first, and a donation that fails never stops the ones after it.

export interface TipeeeEvent {
  id?: number | string;
  ref?: string;
  type?: string;
  created_at?: string;
  inserted_at?: string;
  parameters?: { username?: unknown; amount?: number | string; currency?: unknown; message?: unknown } | null;
  'parameters.amount'?: number | string;
}
export interface Donation { id: string; user: string; amount: number; currency: string; at: number }

/** The donor's name whatever type it comes as (digits only = a number); empty = «Anonim». */
export const donorName = (v: unknown): string => (typeof v === 'string' || typeof v === 'number' ? String(v).trim() : '') || 'Anonim';

// TipeeeStream answers with offsets like "+0100"; make them ISO ("+01:00") before parsing.
export const parseDate = (s?: string) => Date.parse(String(s ?? '').replace(/([+-]\d\d)(\d\d)$/, '$1:$2'));

export interface Sinks {
  /** A euro donation while live: onto the clock. Throws when it wasn't recorded. */
  record(d: Donation): Promise<void>;
  /** Another currency: waits on /mod for a moderator. */
  skip(d: Donation): Promise<void>;
  /** Not live: the practice clock. */
  rehearse(d: Donation): Promise<void>;
}

/** Goes through the list oldest first. `newest`: where the next read starts, never past a donation that failed,
 *  so it is tried again every run (record_event dedupes the others). */
export async function processDonations(
  events: TipeeeEvent[], o: { live: boolean; started: number; timerStarted: number; since: number }, to: Sinks,
): Promise<{ newest: number; counted: number; failed: { id: string; error: string }[] }> {
  let newest = o.since;
  let counted = 0;
  const failed: { id: string; error: string }[] = [];
  for (const e of events) {
    const id = `tipeee:${e?.id ?? e?.ref ?? ''}`;
    try {
      if (e.type && e.type !== 'donation') continue;
      const at = parseDate(e.created_at ?? e.inserted_at);
      if (!Number.isFinite(at) || at < o.started) continue;
      const p = e.parameters ?? {};
      const d: Donation = {
        id, user: donorName(p.username), amount: Number(p.amount ?? e['parameters.amount']) || 0,
        currency: String(p.currency ?? 'EUR').toUpperCase(), at,
      };
      if (d.amount > 0 && id !== 'tipeee:') {
        if (!o.live) await to.rehearse(d);
        else if (at >= o.timerStarted) {
          // Euros only (owner, 23 Nov 2026, B-09): no conversion table.
          if (d.currency !== 'EUR') await to.skip(d);
          else { await to.record(d); counted++; }
        }
      }
      if (!failed.length) newest = Math.max(newest, at);
    } catch (err) {
      failed.push({ id, error: String((err as Error)?.message ?? err) });
    }
  }
  return { newest, counted, failed };
}
