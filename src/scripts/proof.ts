// /mod «Descarcă dovezile» (owner, 19 Dec 2026): turns public.mod_proof() (the append-only audit.log) into a
// CSV a person can open in Excel: every entry, change and removal with the time and who did it, and at every
// draw the full list of chances it drew from, with its SHA-256 fingerprint. «;» separator + BOM so Romanian
// Excel opens it as columns with diacritics.

type Row = Record<string, any>;
export interface Proof {
  now: string;
  raffle: { id: number; prize: string; sponsor: string | null; rule: string; points_cost: number | null } | null;
  log: { id: number; at: string; tbl: string; op: string; by: string | null; old: Row | null; new: Row | null }[];
  names?: Record<string, string>;
  items?: Record<string, string>;
}

const time = (iso: string) => new Date(iso).toLocaleString('sv-SE', { timeZone: 'Europe/Bucharest' });
const OP: Record<string, string> = { insert: 'Adăugat', update: 'Schimbat', delete: 'Șters' };
const WHERE: Record<string, string> = {
  raffles: 'Tombola', raffle_entries: 'Puncte de canal', raffle_tickets: 'Bilet de la roată', raffle_manual: 'Listă externă',
  raffle_discord_posts: 'Discord', raffle_draws: 'Tragere', bingo_settings: 'Setări bingo', bingo_items: 'Eveniment bingo',
  bingo_picks: 'Linie bingo', bingo_draws: 'Tragere bingo',
};
const SKIP = new Set(['id', 'raffle_id', 'created_at', 'updated_at', 'reward_creating_at', 'twitch_title_dirty']);

/** Fields that changed, as «name: old → new». */
function changed(o: Row | null, n: Row | null): string {
  if (!o || !n) return '';
  return Object.keys(n).filter((k) => !SKIP.has(k) && JSON.stringify(o[k]) !== JSON.stringify(n[k]))
    .map((k) => `${FIELD[k] ?? k}: ${short(o[k])} → ${short(n[k])}`).join(' · ');
}
const FIELD: Record<string, string> = {
  entries_closed_at: 'înscrieri închise', ended_at: 'încheiată', prize: 'premiu', sponsor: 'sponsor', rule: 'regula',
  points_cost: 'puncte', on_stream: 'pe stream', twitch_reward_id: 'recompensa pe Twitch', given_at: 'dat',
  given_by: 'dat de', shown_at: 'pe ecran', status: 'stare', chances: 'șanse', happened_at: 'bifat',
  opens_at: 'se deschide', closes_at: 'se închide', include_mods: 'moderatori pe listă',
  allow_past_winners: 'câștigători de la alte tombole', allow_repeat: 'poate câștiga din nou',
};
const ISO = /^\d{4}-\d\d-\d\dT\d\d:\d\d/;
const short = (v: unknown) => (v == null ? '—' : typeof v === 'object' ? JSON.stringify(v)
  : typeof v === 'string' && ISO.test(v) ? time(v) : v === true ? 'da' : v === false ? 'nu' : String(v));

export function proofCsv(p: Proof): string {
  const names = p.names ?? {};
  const who = (r: Row) => r.display_name || r.login || r.author_login || r.author_name || r.name || names[r.viewer_id] || '';
  const out: string[][] = [['Ora (România)', 'Ce', 'Unde', 'Persoana', 'Șanse', 'Făcut de', 'Detalii']];
  for (const l of p.log) {
    const r = (l.new ?? l.old ?? {}) as Row;
    const at = time(l.at);
    if (l.tbl === 'raffle_list' || l.tbl === 'bingo_list') {
      const list = (r.list ?? []) as Row[];
      out.push([at, `Lista tragerii #${r.draw_id}`, l.tbl === 'bingo_list' ? 'Bingo' : 'Tombolă', '', String(r.chances),
        l.by ?? '', `amprenta SHA-256 ${r.fingerprint}`]);
      const per = new Map<string, { name: string; n: number; ok: boolean }>();
      for (const e of list) {
        const key = String(e.tid ?? e.id ?? String(e.login ?? '').toLowerCase());
        const cur = per.get(key) ?? { name: String(e.login ?? e.shown ?? ''), n: 0, ok: false };
        cur.n += 1;
        cur.ok ||= e.ok ?? !e.won;
        per.set(key, cur);
      }
      for (const v of [...per.values()].sort((a, b) => a.name.localeCompare(b.name)))
        out.push([at, `Pe lista tragerii #${r.draw_id}`, '', v.name, String(v.n), '', v.ok ? '' : 'nu putea câștiga (regulile tombolei)']);
      continue;
    }
    let what = OP[l.op] ?? l.op;
    let chances = '';
    let detail = l.op === 'update' ? changed(l.old, l.new) : '';
    if (l.tbl === 'raffle_entries' || l.tbl === 'raffle_tickets') {
      what = l.op === 'insert' ? 'Intrare' : l.op === 'delete' ? 'Scoasă' : what;
      chances = '1';
      if (l.tbl === 'raffle_entries' && r.redemption_id) detail = `Twitch: ${r.redemption_id}`;
      if (l.tbl === 'raffle_tickets') detail = `învârtirea #${r.spin_id}`;
    } else if (l.tbl === 'raffle_manual') {
      what = l.op === 'insert' ? 'Intrare' : l.op === 'delete' ? 'Scoasă' : 'Șanse schimbate';
      chances = l.op === 'update' ? `${l.old?.chances} → ${l.new?.chances}` : String(r.chances ?? '');
      if (l.op !== 'update') detail = r.added_by ? `adăugat de ${r.added_by}` : '';
    } else if (l.tbl === 'raffle_discord_posts') {
      what = l.op === 'insert' ? 'Postare' : l.op === 'delete' ? 'Postare ștearsă' : `Postare: ${r.status}`;
    } else if (l.tbl === 'raffle_draws' || l.tbl === 'bingo_draws') {
      if (l.op === 'insert') { what = 'Câștigător'; detail = `din ${r.entrants_total} persoane`; }
    } else if (l.tbl === 'bingo_picks') {
      what = l.op === 'insert' ? 'Linie aleasă' : l.op === 'delete' ? 'Linie ștearsă' : 'Linie schimbată';
      detail = ((r.items ?? []) as number[]).map((i) => p.items?.[i] ?? `#${i}`).join(' · ');
    } else if (l.tbl === 'bingo_items' && l.op === 'update' && l.new?.happened_at && !l.old?.happened_at) {
      what = 'Eveniment bifat';
      detail = String(r.label ?? r.title ?? r.text ?? '');
    } else if (l.tbl === 'raffles' && l.op === 'insert') {
      detail = String(r.prize ?? '');
    }
    out.push([at, what, WHERE[l.tbl] ?? l.tbl, l.tbl === 'raffles' || l.tbl === 'bingo_settings' || l.tbl === 'bingo_items' ? '' : who(r), chances, l.by ?? '', detail]);
  }
  // A value starting with = + - @ would be a live formula in Excel: make it text (security review, 19 Dec 2026).
  const cell = (v: string) => {
    const s = /^[=+\-@\t\r]/.test(v) ? `'${v}` : v;
    return /[;"\n\r]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
  };
  return '\uFEFF' + out.map((row) => row.map(cell).join(';')).join('\r\n') + '\r\n';
}

export function proofFileName(p: Proof): string {
  const day = time(p.now).slice(0, 10);
  const what = p.raffle ? `tombola-${p.raffle.id}-${p.raffle.prize}` : 'bingo';
  const slug = what.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '').slice(0, 60);
  return `dovezi-${slug}-${day}.csv`;
}
