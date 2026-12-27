// The data the page shows. It comes from Supabase for normal visitors
// (src/scripts/live.ts) or from the sample (src/data/sample.ts) with ?demo.

export type Status = 'upcoming' | 'live' | 'ended';
export type BoardTab = 'donations' | 'gifts' | 'bits' | 'hours';

/** id: the event's id, so the overlay can queue every new one; big: a 20+ gift, 50 €+ or 5,000+ bits. */
export interface TickerItem {
  time: string; user: string; what: string; color: string; id?: number; big?: boolean; at?: number;
  /** The raw event, for Iceman's bubble (which group of lines) and the overlay. */
  kind?: string; tier?: string | null; qty?: number; seconds?: number;
  /** The bubble line the server picked for this event (same as in Twitch chat); null = fallback, undefined = pick here. */
  line?: string | null;
}
export interface Pop { time: string; user: string; left: string; delay: string; color: string }
export interface Challenge { id: string; title: string; desc: string; votes: number }
export interface UpNext { n: number; title: string; round: number; pct: string; when: string }
export interface Completed { title: string; when: string; clip: string | null }
/** [short label on the wheel, full prize name, label colour] */
/** raffle: for a ticket slice, what its raffle gives (raffles.prize), shown in brackets in the wheel's prize list. */
export type Prize = [short: string, full: string, color: string, sponsor?: string | null, raffle?: string | null];
export interface Win { user: string; prize: string; ago: string; sponsor?: string | null }
/**
 * Milestone Maraton: unlocked when the donation total (€) reaches threshold.
 * done/clip/when are set by moderators on /mod: done = it happened live
 * (with the clip link for «Ai ratat? Vezi clipurile»), when = when an
 * unlocked one is planned («vineri seara»).
 */
export interface Goal { title: string; threshold: number; sponsor?: string | null; doneAt?: number | null; clip?: string | null; when?: string | null }
/** The six groups of Iceman's bubble lines (moderators write them on /mod). */
export type LineGroup = 'sub' | 'sub23' | 'gift' | 'donSmall' | 'donBig' | 'bits';
/** One window of the Advent calendar (day 1 = the start day). */
export interface AdventDay { day: number; note: string; clip: string | null; sponsor: string | null }
export interface Round { id: number; number: number; closesAt: number }
export interface BingoItem { id: number; label: string; happened: boolean }
/** Prediction bingo: open from opensAt (null = not yet) to closesAt (null = until a moderator closes it); all 5 happen → raffle. */
export interface Bingo {
  opensAt: number | null; closesAt: number | null; prize: string; prizeSponsor?: string | null; prizeUrl?: string | null; players: number; items: BingoItem[];
  /** Everyone drawn so far (public names), oldest first. */
  winners?: { id: number; name: string; at: number }[];
  /** The latest draw for the overlay reel: entries at the time, the winner, when to play it. */
  /** kind: 'bingo' or 'tombola' (a raffle drawn on /mod → PREMII → Tombole); prize/sponsor are the raffle's. */
  draw?: { id: number; name: string; at: number; shownAt: number; entrants: string[]; total: number; kind?: 'bingo' | 'tombola'; prize?: string; sponsor?: string | null } | null;
}

/** The raffle on stream (part 'raffle', OBS piece «Tragerea la sorți»; migration 20261221100000). */
export interface RaffleStage {
  id: number; prize: string; sponsor: string | null; rule: 'all' | 'subs' | 'hours' | 'points' | 'discord' | 'legends' | 'codes'; hours: number | null; cost: number | null;
  /** open: entries open · ready: put on stream before the draw (list still open) · closed: waiting for the draw · drawn: a winner is on screen */
  phase: 'open' | 'ready' | 'closed' | 'drawn';
  count: number;
  /** Points raffles: the newest entrants (newest first). */
  entries: { name: string; at: number }[];
  /** Automatic lists: a sample of names from the list. */
  sample: string[];
  winners: string[];
  draw: { id: number; name: string; at: number; shownAt: number; entrants: string[]; total: number } | null;
}

/** What one viewer added in total (my_state). */
export interface Mine { seconds: number; subs: number; gifts: number; bits: number; donated: number }
/** One viewer's hours, daily streak and badges from chat presence. */
export interface Loyalty { hours: number; streak: number; best: number; days: number; badges: string[] }
/** Today's totals (Romania calendar day). */
export interface Today { seconds: number; people: number; subs: number; donated: number; bits: number; events: number }
/** Fidelii: top watchers by hours, daily streak (days with 30+ min in chat) and badges. */
/** minutes: total minutes in chat (since 20 Dec 2026; older caches send hours only). */
export interface Loyal { name: string; hours: number; minutes?: number; streak: number; badges: string[] }
/** Free community goal: hours watched together unlock stream events. */
export interface Together { hours: number; goals: { title: string; hours: number }[] }
/** "Acum pe stream": Twitch title + game, or a moderator note. */
export interface NowInfo { title: string | null; game: string | null; viewers: number | null; note: string | null }

/** «Repetiție» (/mod → Overlay OBS): a practice clock for testing the overlay in OBS before the
 * marathon. The overlay uses it while the real marathon isn't live; nothing real is touched. */
export interface Rehearsal {
  until: number;
  endsAt: number;
  pausedUntil: number | null;
  doubleFrom: number | null;
  doubleUntil: number | null;
  last: { n: number; kind: 'donation' | 'gift'; user: string; amount: number; seconds: number; doubled: boolean } | null;
}

/** A sponsor as the site and overlay see it (public fields; edited on /mod → Sponsori). */
export interface Sponsor {
  id: number;
  /** 'partner' = Sponsori (top level), 'supporter' = Parteneri (no main sponsor since 11 Dec 2026). */
  tier: 'partner' | 'supporter';
  name: string;
  logo: string | null;
  role: string | null;
  url: string | null;
  /** Line under the logo on the wall, e.g. «Vezi oferta ASUS ROG» (owner, 16 Dec 2026). */
  cta?: string | null;
  overlayLine: string | null;
  site: boolean;
  overlay: boolean;
  from: number | null;
  until: number | null;
}

export interface SiteData {
  /** The raffle on stream, for the OBS piece (null when none). */
  raffle?: RaffleStage | null;
  /** false until the first answer from the backend (the page then says it's loading, not «starts soon»). */
  loaded?: boolean;
  status: Status;
  /** Epoch ms. */
  startsAt: number | null;
  endsAt: number | null;
  pausedUntil: number | null;
  scheduledEnd: number | null;
  /** "Ora dublă" window (epoch ms). */
  doubleFrom: number | null;
  doubleUntil: number | null;
  /** Sponsor presenting the current/next Ora dublă. */
  doubleSponsor?: string | null;
  subs: number;
  raised: string;
  /** Donation total in euros (milestones). */
  raisedNum: number;
  goals: Goal[];
  /** Newest first. Empty → the placeholder ticker is shown. */
  ticker: TickerItem[];
  pops: Pop[];
  round: Round | null;
  challenges: Challenge[];
  upNext: UpNext[];
  completed: Completed[];
  prizes: Prize[];
  losePrize: number;
  recentWins: Win[];
  boards: Record<BoardTab, [user: string, value: string][]>;
  bingo: Bingo;
  today: Today | null;
  loyal: Loyal[];
  together: Together | null;
  now: NowInfo | null;
  rehearsal?: Rehearsal | null;
  /** «Mod test» on /mod: the whole site runs on fake data until `until` (then everything goes back). */
  testMode?: { until: number; by: string | null } | null;
  /** «Donează și alegi» (scene «Camera de control»): the price list and the requests waiting. */
  tasks?: DonationTasks | null;
  /** «Obiectivul zilei» (OBS piece ?part=day). */
  dayGoal?: DayGoal | null;
  /** «Camera de control»: the background photo uploaded on /mod (null = none, the scene stays transparent). */
  scene?: { bg: string | null } | null;
  /** null = not set up on /mod yet: the site keeps the list from src/data/site.ts. */
  sponsors?: Sponsor[] | null;
  /** Iceman's lines for the hero bubble, per group (fewer than 5 → «Mersi, {nume}!»). */
  lines: Partial<Record<LineGroup, string[]>>;
  /** Donations below this many euros use the «Donație mică» lines. */
  smallDonation: number;
  /** Advent calendar notes and clips set on /mod (missing days use the defaults). */
  advent: AdventDay[];
  /** Demo showcase only: the date the Advent calendar labels start from (the real clock still decides «today»). */
  calendarStart?: number | null;
  /** How many people hold each badge (for the tooltips); null = not known yet. */
  badgeCounts: Record<string, number> | null;
}

/** «Obiectivul zilei» (owner, 26–27 Dec 2026): euros donated since 00:00 Romania time (reset by itself at midnight);
 *  donations made while the clock is frozen aren't counted. `step`: what happens on the way («Song request ON»). */
export interface DayGoal { target: number; reward: string; amount: number; since: number; step: { target: number; reward: string } | null }
/** A finished day of «Obiectivul zilei», as /mod lists it (`day`: 2026-12-27). */
export interface DayResult { day: string; target: number; reward: string; amount: number; met: boolean; seen: boolean }

/** A fixed-price request: one donation of exactly `price` € = this task, with the donor's name. */
export interface DonationTasks {
  menu: { price: number; title: string }[];
  /** note: what the donor picked, written on /mod (e.g. the champion); shown on the OBS box. */
  queue: { id: number; price: number; title: string; name: string; at: number; note?: string | null }[];
  pending: number;
  /** Wheel «Alege campion» / «Alege linie» wins until «Dat»; note = the winner's pick (migration 20270101400000). */
  wheel?: { id: number; title: string; name: string; at: number; note?: string | null }[];
}
