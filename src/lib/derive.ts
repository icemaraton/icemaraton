// Port of the design's renderVals(): turns UI state + site data into the
// values the page shows. Pure, so the build (first paint) and the browser
// (every update) produce exactly the same output.

import { ADVENT_DAYS, adventDates, adventTree, badgeDefs, boardTabs as boardTabDefs, boardUnits, calcOptions, placeholderTicker } from '../data/content';
import { site } from '../data/site';
import type { BoardTab, Loyalty, Mine, SiteData } from '../data/types';
import { bingoLineDefs, bingoSide } from './bingo';
import { WHEEL_NEED, wheelWhen } from './wheel';
import { ago, cleanTitle, count, dateRo, dayRo, duration, fmtInt, pad, safeUrl, timeRo } from './format';

/** Badges from chat presence (private.loyalty in the database). */
export const badgeLabels: Record<string, string> = {
  og: 'Ziua 1 OG', night: 'Tura de noapte', h10: '10 ore', h50: '50 de ore', h100: '100 de ore', streak7: 'Serie de 7 zile',
};

export type Viewer = 'out' | 'nonsub' | 'sub';
export type VoteTab = 'open' | 'next' | 'done';

/** A wheel win that needs a pick: «Alege campion» → champion, «Alege linie» → line (src/data/lol.ts). */
export interface WheelPick { id: number; kind: 'champion' | 'line'; label: string; pick: string | null }

export interface State {
  /** ?demo: sample data, local-only actions and the state switcher. */
  demo: boolean;
  showSnow: boolean;
  /** Epoch ms, ticks every second. */
  now: number;
  viewer: Viewer;
  viewerName: string;
  /** Wheel: spins available now, minutes in chat since the last spin, 2 hours there but the 24 hours still running,
   *  and when the 24 hours end (null: no wait). */
  spins: number;
  watchedNow: number;
  spunNow: boolean;
  wheelReadyAt: number | null;
  /** Bonus spins from secret codes (already counted in `spins`), and the code being typed. */
  bonusSpins: number;
  /** Points per sponsor from «puncte» secret codes. */
  codePoints: { sponsor: string | null; points: number }[];
  /** The entries line under the code box shows only for 45 s after a «puncte» code is claimed (owner, 20 Dec 2026:
   *  it confirms the claim; the raffle cards show the count). */
  codeFlash: boolean;
  /** Wheel wins that need a League of Legends pick (owner, 20 Dec 2026), until a moderator presses «Dat». */
  picks: WheelPick[];
  codeInput: string;
  menu: boolean;
  tab: BoardTab;
  voteTab: VoteTab;
  myVote: string | null;
  toast: 'goal' | 'vote' | 'info' | null;
  info: { eyebrow: string; text: string };
  wheelDeg: number;
  spinning: boolean;
  result: number | null;
  /** Bingo: the 5 events being chosen, and what's saved on the server (null = nothing yet). */
  bingoPick: number[];
  bingoSaved: number[] | null;
  /** This viewer was drawn as a bingo winner. */
  bingoWon: boolean;
  suggestion: string;
  suggestDone: boolean;
  /** false: the viewer chose to appear as "Anonim" in public. */
  isPublic: boolean;
  /** The logged-in viewer's own contribution and loyalty (null when logged out or unknown). */
  mine: Mine | null;
  loyalty: Loyalty | null;
  /** «Cât adaugi tu?»: the chosen option. */
  calcPick: number;
  /** Iceman's bubble: what he says about the latest event (null = nothing yet). */
  bubble: { user: string; what: string; text: string; time: string; accent: string } | null;
  /** Reactions still waiting behind the one on screen. */
  bubbleQueue: number;
  /** Bumped on every reaction; its parity restarts the hop / flash / pop animations. */
  fx: number;
  /** The badge whose explanation is open (tap on phones). */
  badgeTip: string | null;
  /** "Vezi tot" toggles on phones. */
  more: { feed: boolean; loyal: boolean; goals: boolean; days: boolean; prizes: boolean; clips: boolean };
  /** Failed polls in a row (live data); 2+ before the first answer shows «Reîncercăm». */
  connFailures: number;
}

/** «Ai 3 intrări la tombola ASUS ROG.» from the viewer's «puncte» codes since that sponsor's last daily draw
 *  (owner, 20 Dec 2026: was «Ai 3 puncte ASUS ROG.»); '' when none. */
const pointsLine = (list: { sponsor: string | null; points: number }[]): string => {
  const has = list.filter((x) => x.points > 0);
  return has.length ? `Ai ${has.map((x) => `${x.points === 1 ? '1 intrare' : `${x.points} intrări`} la tombola${x.sponsor ? ` ${x.sponsor}` : ''}`).join(' · ')}.` : '';
};

export function initialState(): State {
  return {
    demo: false,
    showSnow: true,
    now: 0,
    viewer: 'out',
    viewerName: '',
    isPublic: true,
    mine: null,
    loyalty: null,
    spins: 0,
    watchedNow: 0,
    spunNow: false,
    wheelReadyAt: null,
    bonusSpins: 0,
    codePoints: [],
    codeFlash: false,
    picks: [],
    codeInput: '',
    menu: false,
    tab: 'donations',
    voteTab: 'open',
    myVote: null,
    toast: null,
    info: { eyebrow: '', text: '' },
    wheelDeg: 0,
    spinning: false,
    result: null,
    bingoPick: [],
    bingoSaved: null,
    bingoWon: false,
    suggestion: '',
    suggestDone: false,
    calcPick: 0,
    bubble: null,
    bubbleQueue: 0,
    fx: 0,
    badgeTip: null,
    more: { feed: false, loyal: false, goals: false, days: false, prizes: false, clips: false },
    connFailures: 0,
  };
}

/** "+30 min", "+1 h", "+2 h 30 min" (the calculator and the bubble). */
export function words(sec: number): string {
  const m = Math.round(sec / 60), h = Math.floor(m / 60), r = m % 60;
  return h ? `+${fmtInt(h)} h${r ? ` ${r} min` : ''}` : `+${r} min`;
}

const roParts = new Intl.DateTimeFormat('en-CA', { timeZone: 'Europe/Bucharest', year: 'numeric', month: '2-digit', day: '2-digit' });
/** Days since 1970 of the Romanian calendar date of `ms` (for day numbers that flip at local midnight). */
/** «Name – what happens» → ['Name', 'what happens']; a title without « – » is all name. */
export function splitGoal(t: string): [string, string] {
  const i = t.indexOf(' – ');
  return i > 0 ? [t.slice(0, i).trim(), t.slice(i + 3).trim()] : [t, ''];
}

export function roDay(ms: number): number {
  const [y, m, d] = roParts.format(new Date(ms)).split('-').map(Number);
  return Math.floor(Date.UTC(y, m - 1, d) / 86_400_000);
}
const shortMonths = ['IAN', 'FEB', 'MAR', 'APR', 'MAI', 'IUN', 'IUL', 'AUG', 'SEP', 'OCT', 'NOI', 'DEC'];
/** Default start (20 Dec 2026, 12:00 Romania) for the Advent calendar before the timer is set. */
const DEFAULT_START = Date.UTC(2026, 11, 20, 10, 0, 0);

const bool = (b: boolean): 'true' | 'false' => (b ? 'true' : 'false');


export function derive(s: State, d: SiteData) {
  // Before the first answer from the backend nothing is known yet: never claim «starts soon»
  // to someone who refreshes in the middle of the marathon.
  const loading = d.loaded === false;
  const retrying = loading && s.connFailures >= 2;
  const statusLive = d.status === 'live';
  const upcoming = d.status === 'upcoming';

  // Countdown: to the end while live (frozen during "Îngheți timpul"), to the start while upcoming.
  let r: number | null = null;
  if (statusLive && d.endsAt !== null) {
    const ref = d.pausedUntil !== null && d.pausedUntil > s.now ? d.pausedUntil : s.now;
    r = Math.max(0, Math.floor((d.endsAt - ref) / 1000));
  } else if (upcoming && d.startsAt !== null) {
    r = Math.max(0, Math.floor((d.startsAt - s.now) / 1000));
  } else if (d.status === 'ended') {
    r = 0;
  }
  // B-08 «zero is final» (owner, 23 Nov 2026): at 00:00:00:00 the marathon is over, even in the
  // seconds before the server's own tick marks it ended; nothing reads LIVE any more.
  const zeroed = statusLive && r === 0;
  const live = statusLive && !zeroed;
  const ended = d.status === 'ended' || zeroed;
  const dd = r === null ? '--' : pad(Math.floor(r / 86400));
  const hh = r === null ? '--' : pad(Math.floor((r % 86400) / 3600));
  const mm = r === null ? '--' : pad(Math.floor((r % 3600) / 60));
  const ss = r === null ? '--' : pad(r % 60);

  // "Ora dublă": running now, or the next scheduled one.
  const doubleNow = d.doubleFrom !== null && d.doubleUntil !== null && s.now >= d.doubleFrom && s.now < d.doubleUntil;
  const doubleSoon = d.doubleFrom !== null && d.doubleFrom > s.now;
  const doubleBy = d.doubleSponsor ? ` Oferită de ${d.doubleSponsor}.` : '';
  const doubleText = doubleNow
    ? `acum, până la ${timeRo(d.doubleUntil!)}.${doubleBy}`
    : doubleSoon ? `${dayRo(d.doubleFrom!, s.now)} la ${timeRo(d.doubleFrom!)}.${doubleBy}` : '';

  const startText = d.startsAt !== null ? dateRo(d.startsAt) : '[DATA DE START]';
  const endDateText = d.scheduledEnd !== null ? dateRo(d.scheduledEnd) : site.endDate;

  const isOut = s.viewer === 'out';
  const isNonsub = s.viewer === 'nonsub';
  const isSub = s.viewer === 'sub';

  // Milestone Maraton: unlocked by the donation total (€).
  const subs = d.subs;
  const raised = d.raisedNum;
  const marks = d.goals.map((g) => g.threshold);
  let foundCurrent = false;
  let nextIdx = marks.length - 1;
  const goals = d.goals.map((g, i) => {
    const t = g.threshold;
    const done = raised >= t;
    const current = !done && !foundCurrent;
    if (current) { foundCurrent = true; nextIdx = i; }
    const prev = i === 0 ? 0 : marks[i - 1];
    const pct = Math.max(0, Math.min(100, Math.round(((raised - prev) / (t - prev)) * 100))) + '%';
    return {
      no: pad(i + 1), threshold: fmtInt(t) + ' €', title: g.title, sponsor: g.sponsor ?? '',
      done, current, locked: !done && !current, pct,
      numColor: done ? 'var(--ice)' : current ? '#FFFFFF' : '#2A3445',
      titleColor: done ? '#AEB8C7' : current ? '#F2F5FA' : '#8C97A8',
      deco: done ? 'line-through' : 'none',
    };
  });
  const unlockedCount = goals.filter((g) => g.done).length;
  const lastUnlocked = unlockedCount > 0 ? goals[unlockedCount - 1] : null;
  const nextMark = marks[nextIdx] ?? 0;
  const prevMark = nextIdx <= 0 ? 0 : marks[nextIdx - 1];
  const progress = nextMark > prevMark ? Math.max(0, Math.min(100, ((raised - prevMark) / (nextMark - prevMark)) * 100)) : 0;

  // Ticker: real events once there are any.
  const tick = d.ticker.length > 0 ? d.ticker : placeholderTicker(startText);
  const tickerTwice = tick.concat(tick, tick, tick);

  // Vote
  const round = d.round;
  const roundOpen = round !== null && s.now < round.closesAt;
  const rl = round ? Math.max(0, Math.floor((round.closesAt - s.now) / 1000)) : 0;
  const roundLeft = rl >= 3600
    ? `${Math.floor(rl / 3600)}:${pad(Math.floor((rl % 3600) / 60))}:${pad(rl % 60)}`
    : `${pad(Math.floor(rl / 60))}:${pad(rl % 60)}`;
  const roundLabel = !round ? '' : roundOpen ? `Runda ${round.number} se închide în` : `Runda ${round.number} s-a închis`;
  const myVote = isSub ? s.myVote : null;
  // Tallies already include the viewer's own vote (live and demo backend alike).
  const withMine = d.challenges;
  const total = withMine.reduce((a, c) => a + c.votes, 0);
  const maxVotes = Math.max(0, ...withMine.map((c) => c.votes));
  const canVote = isSub && roundOpen;
  const challenges = withMine.map((c, i) => {
    const mine = myVote === c.id;
    const leading = maxVotes > 0 && c.votes === maxVotes;
    return {
      id: c.id, n: i + 1, title: c.title, desc: c.desc, votesText: fmtInt(c.votes),
      pct: (total ? Math.round((c.votes / total) * 100) : 0) + '%', leading,
      rowBg: mine ? 'rgba(92,203,255,0.07)' : 'transparent',
      numColor: mine ? 'var(--ice)' : leading ? '#FFFFFF' : '#2A3445',
      bar: mine ? 'var(--ice)' : leading ? '#FFFFFF' : '#4A5568',
      canVote, locked: !canVote, lockText: isSub ? 'Runda închisă' : 'Doar abonați',
      pressed: bool(mine),
      btnLabel: mine ? 'Votul tău ✓' : myVote ? 'Mută votul aici' : 'Votează',
      btnBg: mine ? 'var(--ice)' : 'transparent',
      btnColor: mine ? '#04101A' : '#F2F5FA',
      btnBorder: mine ? 'var(--ice)' : '#F2F5FA',
    };
  });
  const myTitle = myVote ? d.challenges.find((c) => c.id === myVote)?.title ?? '' : '';
  const voteHint = !roundOpen
    ? 'Așteaptă următoarea rundă de vot.'
    : myVote ? 'Ai votat. Îl poți muta.' : 'Ai 1 vot în runda asta.';
  const vt = s.voteTab;
  const voteTabs = ([['open', 'Vot deschis'], ['next', 'Urmează'], ['done', 'Făcute']] as [VoteTab, string][]).map(([id, label]) => ({
    id, label, sel: vt === id,
    line: vt === id ? 'var(--ice)' : 'transparent',
    color: vt === id ? '#F2F5FA' : '#7D8899',
  }));

  // Wheel
  const spinning = s.spinning;
  const res = s.result;
  const hasResult = res !== null && !spinning && !isOut;
  const isLose = res === d.losePrize;
  // Wheel: everyone logged in, 2 hours in chat since the last spin and 24 hours after it = 1 spin, kept until used.
  const NEED = WHEEL_NEED;
  const watched = Math.min(NEED, Math.max(0, s.watchedNow));
  const readyAt = s.wheelReadyAt !== null && s.wheelReadyAt > s.now ? s.wheelReadyAt : null;
  const spins = s.spins;
  const wheelLive = live;
  const flakesNote = !wheelLive ? 'Roata se deschide odată cu maratonul.'
    : spins > 0 ? 'Rotirea ta te așteaptă. Următoarea vine la 24 de ore după ce învârți.'
    : readyAt !== null && watched >= NEED ? `Următoarea rotire ${wheelWhen(readyAt, s.now)}.`
    : readyAt !== null ? `Următoarea rotire ${wheelWhen(readyAt, s.now)}, cu ${watched === 0 ? '2 ore' : `încă ${count(NEED - watched, 'minut', 'minute')}`} în chat.`
    : `Încă ${count(NEED - watched, 'minut', 'minute')} în chat pentru o rotire.`;
  const segDeg = 360 / Math.max(1, d.prizes.length);
  const prizes = d.prizes.map((p, i) => ({ short: p[0], color: p[2], rot: 'rotate(' + (i * segDeg + segDeg / 2 - 90) + 'deg)' }));

  // Toast
  let toastOn = false, toastEyebrow = '', toastText = '', toastColor = '#FFFFFF', toastBorder = '#FFFFFF';
  if (s.toast === 'goal' && live && lastUnlocked) {
    toastOn = true; toastEyebrow = 'Milestone deblocat';
    toastText = 'Nr. ' + lastUnlocked.no + ' · ' + lastUnlocked.title;
  } else if (s.toast === 'vote' && myVote) {
    toastOn = true; toastEyebrow = 'Vot înregistrat'; toastText = myTitle;
    toastColor = 'var(--ice)'; toastBorder = 'var(--ice)';
  } else if (s.toast === 'info') {
    toastOn = true; toastEyebrow = s.info.eyebrow; toastText = s.info.text;
  }

  // Leaderboard
  const tab = s.tab;
  const board = d.boards[tab].map((row, i) => ({
    rank: i + 1, user: row[0], value: row[1], unit: boardUnits[tab],
    rankColor: i === 0 ? '#FFFFFF' : i < 3 ? 'var(--ice)' : '#4A5568',
  }));
  const boardTabs = boardTabDefs.map(([id, label]) => ({
    id, label, sel: tab === id,
    line: tab === id ? 'var(--ice)' : 'transparent',
    color: tab === id ? '#F2F5FA' : '#7D8899',
  }));

  // ---- Comunitatea ----
  const live0 = d.status === 'live';
  const dayNumber = live0 && d.startsAt !== null && s.now >= d.startsAt ? Math.floor((s.now - d.startsAt) / 86_400_000) + 1 : null;
  // "Acum pe stream": a moderator note wins; otherwise the cleaned Twitch title and game.
  const nowBits = d.now?.note ? [d.now.note] : [cleanTitle(d.now?.title ?? null), d.now?.game ?? ''].filter(Boolean);
  const nowText = [...nowBits, ...(dayNumber ? [`Ziua ${dayNumber}`] : [])].join(' · ');

  // Legends: the top 5 of the running totals, per category.
  const legendRows = (rows: [string, string][], unit: string) => rows.slice(0, 5).map((r, i) => ({ rank: i + 1, name: r[0], total: r[1], unit }));
  const legendsDon = legendRows(d.boards.donations, '€');
  const legendsGifts = legendRows(d.boards.gifts, 'subs');
  const legendsBits = legendRows(d.boards.bits, 'biți');

  const T = d.today;
  const todayBig = T ? `+${duration(T.seconds)}` : '+0 min';
  const todayLine = T
    ? [count(T.people, 'om', 'oameni'), count(T.subs, 'sub', 'subs'), `${fmtInt(T.donated)} €`, ...(T.bits ? [count(T.bits, 'bit', 'biți')] : [])].join(' · ')
    : 'Încă nimic azi.';
  const recentFeed = d.ticker.filter((t) => t.time !== '—').slice(0, 6).map((t) => ({ ...t, agoText: t.at ? ago(t.at, s.now) : '' }));

  const loyalRows = d.loyal.map((l, i) => ({ rank: i + 1, name: l.name, hours: l.minutes != null ? duration(l.minutes * 60) : count(l.hours, 'oră', 'ore'), streak: l.streak,
    streakText: l.streak ? `${count(l.streak, 'zi', 'zile')} la rând` : '', badges: l.badges.map((b) => badgeLabels[b] ?? b),
    badgeIds: badgeDefs.filter((b) => l.badges.includes(b.id)).map((b) => b.id),
    who: Object.fromEntries(l.badges.map((b) => [b, d.badgeCounts?.[b] !== undefined ? `O au ${count(d.badgeCounts[b], 'om', 'oameni')} din chat` : ''])) as Record<string, string> }));

  const G = d.together;
  const tHours = G?.hours ?? 0;
  const tGoals = (G?.goals ?? []).map((g) => ({ ...g, done: tHours >= g.hours }));
  const tNext = tGoals.find((g) => !g.done) ?? null;
  const tPrev = [...tGoals].reverse().find((g) => g.done)?.hours ?? 0;
  const togetherPct = tNext ? Math.max(0, Math.min(100, Math.round(((tHours - tPrev) / (tNext.hours - tPrev)) * 100))) + '%' : '100%';

  const M = s.mine, L = s.loyalty;
  const mineStats = M ? [
    { value: `+${duration(M.seconds)}`, label: 'adăugate de tine' },
    ...(M.subs || M.gifts ? [{ value: fmtInt(M.subs + M.gifts), label: M.gifts ? `subs (${fmtInt(M.gifts)} dăruite)` : 'subs' }] : []),
    ...(M.donated ? [{ value: `${fmtInt(M.donated)} €`, label: 'donați' }] : []),
    ...(M.bits ? [{ value: fmtInt(M.bits), label: 'biți' }] : []),
    { value: L ? count(L.hours, 'oră', 'ore') : '0 ore', label: 'în chat' },
    { value: L?.streak ? count(L.streak, 'zi', 'zile') : '0 zile', label: 'la rând' },
  ] : [];

  // Bingo: moderators open it, viewers pick a line until they close it; then moderators tick
  // what happens; all 5 → raffle. Not open yet = «soon» (the card shows, no picks).
  const B = d.bingo;
  const bingoPhase: 'soon' | 'open' | 'closed' = B.opensAt === null || s.now < B.opensAt ? 'soon'
    : B.closesAt !== null && s.now >= B.closesAt ? 'closed' : 'open';
  const bingoOpen = bingoPhase === 'open';
  const bingoSoon = bingoPhase === 'soon';
  const bingoDone = bingoPhase === 'closed';
  const pick = s.bingoPick;
  const saved = s.bingoSaved;
  const mine = bingoOpen ? pick : (saved ?? []);
  const sameAsSaved = saved !== null && saved.length === pick.length && pick.every((id) => saved.includes(id));
  // The card is n×n, n = 3, 4 or 5 (row by row, set on /mod); a pick is one line: a row, a column or a diagonal.
  const side = bingoSide(B.items.length);
  const grid = side ? B.items : [];
  const ids = grid.map((it) => it.id);
  const lineDefs = bingoLineDefs(ids);
  const lineLen = side ?? 5;
  const sameSet = (a: number[], b: number[]) => a.length === b.length && a.every((x) => b.includes(x));
  const bingoLines = lineDefs.map((l, n) => {
    const on = mine.length === lineLen && sameSet(l.ids, mine);
    const names = l.ids.map((id) => grid.find((it) => it.id === id)?.label ?? '').join(', ');
    return { n, arrow: l.arrow, on, pressed: bool(on), disabled: !bingoOpen, aria: `Alege ${l.name}: ${names}` };
  });
  const bingo = grid.map((it) => {
    const on = mine.includes(it.id);
    const hit = bingoDone && it.happened;
    return {
      id: it.id, text: it.label, on, hit,
      bg: on ? (bingoOpen || hit ? 'var(--ice)' : 'rgba(63,208,255,0.12)') : '#0B1018',
      color: on && (bingoOpen || hit) ? '#04101A' : '#C9D2DF',
      border: on ? 'var(--ice)' : hit ? '#4A5568' : '#1A2230',
    };
  });
  const lineIdx = bingoLines.findIndex((l) => l.on);
  const bingo2 = grid.map((it) => {
    const on = mine.includes(it.id);
    const hit = bingoDone && it.happened;
    return { id: it.id, text: it.label, on, hit, cls: on && hit ? 'mine hit' : on ? 'mine' : hit ? 'hit' : '' };
  });
  const myLine = lineIdx >= 0 ? lineDefs[lineIdx].ids.map((id) => {
    const it = grid.find((x) => x.id === id);
    return { text: it?.label ?? '', hit: bingoDone && !!it?.happened };
  }) : [];
  const lineHits = myLine.filter((l) => l.hit).length;
  const hits = bingoDone && saved ? saved.filter((id) => B.items.find((it) => it.id === id)?.happened).length : 0;
  const isBingo = bingoDone && saved !== null && saved.length > 0 && hits === saved.length;
  const closeText = B.closesAt !== null ? `${dateRo(B.closesAt)}, la ${timeRo(B.closesAt)}` : '';
  const openText = B.opensAt !== null ? `${dateRo(B.opensAt)}, la ${timeRo(B.opensAt)}` : '';
  const prize = (B.prize && !B.prize.startsWith('[') ? B.prize : 'premiul cel mare') + (B.prizeSponsor ? ` de la ${B.prizeSponsor}` : '');
  const bingoStatus = bingoSoon
    ? (openText ? `Bingo se deschide pe ${openText}.` : 'Bingo se deschide în curând.')
    : bingoOpen
    ? (closeText ? `Alegerile se închid pe ${closeText}.` : 'Alegerile sunt deschise.')
    : 'Alegerile s-au închis.';
  const bingoNote = bingoSoon
    ? (openText ? `Alegerile se deschid pe ${openText}.` : 'Alegerile se deschid în curând.')
    : bingoOpen
    ? (isOut ? 'Alege o linie și conectează-te ca s-o salvezi.'
      : sameAsSaved ? 'Linie salvată. O poți schimba până la închidere.'
      : saved ? 'Ai schimbat linia. Salvează.'
      : 'Alege o linie, apoi salvează.')
    : s.bingoWon && !isOut ? `Ai câștigat la tragerea la sorți: ${prize}!`
    : isOut ? 'Conectează-te cu Twitch ca să-ți vezi linia.'
    : !saved ? 'Nu ai ales o linie.'
    : isBingo ? `BINGO! Ești la tragerea pentru ${prize}.`
    : `${hits} din ${saved.length} s-au întâmplat până acum.`;
  const bingoBtn = isOut ? 'Conectează-te ca să salvezi' : pick.length < lineLen ? 'Alege o linie' : sameAsSaved ? 'Linie salvată ✓' : 'Salvează linia';
  const bingoBtnClass = isOut ? 'btn-twitch' : pick.length === lineLen && !sameAsSaved ? 'btn-primary' : 'btn-ghost';


  // ---- Layout v2: hero stage ----
  const realFeed = d.ticker.filter((t) => t.time !== '—');
  const heroRecent = realFeed.slice(0, 4).map((t, i) => ({
    time: t.time, user: t.user, what: t.what, fresh: i === 0 && s.fx > 0,
    bg: i === 0 ? '#0E1A28' : '#090C11', border: i === 0 ? 'var(--ice)' : '#1C2230', op: [1, 0.85, 0.65, 0.45][i],
  }));
  const chip = realFeed[0] ?? null;
  const fxOn = s.fx > 0;
  const calcI = Math.min(Math.max(0, s.calcPick), calcOptions.length - 1);
  const calcSec = calcOptions[calcI].seconds * (doubleNow ? 2 : 1);
  const rClock = (x: number) => `${Math.floor(x / 86400)}z ${pad(Math.floor((x % 86400) / 3600))}:${pad(Math.floor((x % 3600) / 60))}:${pad(x % 60)}`;
  const calcAtOn = live && r !== null;
  // B-31 / V3 (a): the server adds time only while the timer is live, so outside it the calculator
  // says so instead of implying the time is added now.
  const calcNote = loading || live ? ''
    : upcoming ? `Timpul se adaugă de la start${d.startsAt !== null ? `, pe ${dateRo(d.startsAt)}, la ${timeRo(d.startsAt)}` : ''}.`
    : 'Subathonul s-a încheiat.';

  // ---- Badges (the viewer's six, in order of difficulty) ----
  const held = new Set(s.loyalty?.badges ?? []);
  if (held.has('h100')) held.add('h50');
  if (held.has('h50')) held.add('h10');
  const hrs = s.loyalty?.hours ?? 0;
  const progressFor = (id: string) => ({
    og: 'doar în ziua 1', h10: `${fmtInt(Math.min(hrs, 10))} din 10 h`, night: 'o oră între 00 și 06',
    streak7: `${Math.min(s.loyalty?.streak ?? 0, 7)} din 7 zile`, h50: `${fmtInt(Math.min(hrs, 50))} din 50 h`, h100: `${fmtInt(Math.min(hrs, 100))} din 100 h`,
  } as Record<string, string>)[id] ?? '';
  const whoHas = (id: string) => {
    const n = d.badgeCounts?.[id];
    if (n === undefined) return '';
    return n === 0 ? 'Încă n-o are nimeni din chat' : n === 1 ? 'O are 1 om din chat' : `O au ${count(n, 'om', 'oameni')} din chat`;
  };
  // Tier only (owner, 23 Nov): gamers read the tier, no «ușor / greu» needed.
  const tierNames = { bronze: 'bronz', silver: 'argint', gold: 'aur', plat: 'platină', prism: 'legendar' };
  const myBadges = badgeDefs.map((b) => ({ ...b, earned: held.has(b.id),
    note: held.has(b.id) ? 'câștigată' : isOut ? tierNames[b.tier] : progressFor(b.id), who: whoHas(b.id), open: s.badgeTip === b.id }));
  const tip = s.badgeTip ? myBadges.find((b) => b.id === s.badgeTip) ?? null : null;

  // ---- Milestone Maraton: track → next goal → clips ----
  const N = d.goals.length;
  const start0 = d.startsAt;
  const track = d.goals.map((g, i) => {
    const happened = !!g.doneAt;
    const unlocked = raised >= g.threshold;
    const state = happened ? 'done' : unlocked ? 'unlocked' : goals[i]?.current ? 'next' : 'rest';
    return { no: pad(i + 1), title: g.title, amount: fmtInt(g.threshold) + ' €', state, sponsor: g.sponsor ?? '', clip: g.clip ?? null };
  });
  const happenedCount = track.filter((t) => t.state === 'done').length;
  const pending = track.find((t) => t.state === 'unlocked') ?? null;
  const pendingWhen = pending ? d.goals[Number(pending.no) - 1]?.when ?? '' : '';
  // Desktop track: at most 12 points, a window that follows the next milestone (3 behind it).
  const WIN = 12;
  const w0 = Math.max(0, Math.min(unlockedCount - 3, N - WIN));
  const trackWin = track.slice(w0, w0 + WIN);
  const W = trackWin.length;
  const step = W ? 100 / W : 0;
  const lineL = w0 > 0 ? 0 : step / 2, lineR = w0 + W < N ? 0 : step / 2;
  const at = unlockedCount - 1 - w0 + (unlockedCount < N ? progress / 100 : 0);  // in points, from the first shown
  const fillW = unlockedCount === 0 ? 0 : Math.max(0, Math.min(100 - lineR - lineL, (at + 0.5) * step - lineL));
  const nextGoal = unlockedCount < N ? d.goals[unlockedCount] : null;
  const clips = d.goals.map((g, i) => ({ g, i })).filter(({ g }) => g.doneAt && g.clip).map(({ g, i }) => ({
    no: pad(i + 1), title: g.title, clip: g.clip!, amount: fmtInt(g.threshold) + ' €',
    when: g.doneAt && start0 ? `Ziua ${Math.max(1, roDay(g.doneAt) - roDay(start0) + 1)}` : '',
  })).reverse().map((c, k) => ({ ...c, more: k >= 3 }));  // newest first; on wide screens the first 3
  const segs = track.map((t) => ({
    bg: t.state === 'done' ? 'var(--ice)' : t.state === 'unlocked' ? '#F2F5FA'
      : t.state === 'next' ? `linear-gradient(90deg, var(--ice) ${progress.toFixed(0)}%, #1A2230 ${progress.toFixed(0)}%)` : '#1A2230',
  }));

  // ---- Wheel: slices and the prize list by category ----
  const slices = d.prizes.map((p, i) => ({ label: p[0].toUpperCase(), sponsor: !!p[3], lose: i === d.losePrize }));
  const cat = (p: SiteData['prizes'][number], i: number) =>
    p[3] ? 0 : i === d.losePrize ? 3 : /^\+\s*\d+\s*min/i.test(p[0]) ? 1 : 2;
  const catNames = ['Premii de la sponsori', 'Timp pe cronometru', 'Pe stream', 'Mai încearcă'];
  const catColors = ['#E6C46A', '#F2F5FA', '#F2F5FA', '#8C97A8'];
  const prizeGroups = catNames.map((name, k) => {
    const list = d.prizes.map((p, i) => ({ p, i })).filter(({ p, i }) => cat(p, i) === k);
    return { name, color: catColors[k], count: list.length,
      // A ticket slice shows what its raffle gives in brackets (owner, 16 Dec 2026); other sponsor prizes the sponsor.
      items: k === 3 ? 'peste 24 de ore ai o rotire nouă' : list.map(({ p }) => p[4] ? `${p[1]} (${p[4]})` : p[3] ? `${p[1]} (${p[3]})` : p[1]).join(', ') };
  }).filter((g) => g.count > 0);

  // ---- Advent calendar: the 22 days ----
  const startAt = d.startsAt ?? DEFAULT_START;
  const todayN = roDay(s.now) - roDay(startAt) + 1;
  const advent = Array.from({ length: ADVENT_DAYS }, (_, k) => {
    const n = k + 1;
    const at = (d.calendarStart ?? startAt) + k * 86_400_000;
    const parts = roParts.format(new Date(at)).split('-').map(Number);
    const set = d.advent.find((a) => a.day === n);
    const md = `${pad(parts[1])}-${pad(parts[2])}`;
    const fixed = n === 1 ? 'Startul' : n === ADVENT_DAYS ? 'Finalul programat' : adventDates[md] ?? '';
    const note = [set?.note || fixed, set?.sponsor ?? ''].filter(Boolean).join(' · ');
    return { n: pad(n), date: `${parts[2]} ${shortMonths[parts[1] - 1]}`, note, clip: set?.clip ?? null,
      past: n < todayN, today: n === todayN, future: n > todayN, holiday: adventTree.includes(md) };
  });
  const dayFrom = Math.min(Math.max(0, todayN - 4), ADVENT_DAYS - 8);

  // «Ce poți face acum» (DESIGN.md §4, V5): up to three things this viewer can do right now,
  // built only from what the page already knows. Only while live; nothing invented, no urgency.
  // clock: a ticking time after the text, drawn with same-width digits (views.nextRow).
  type NextTile = { key: string; title: string; text: string; clock?: string; href?: string; action?: string };
  const bingoDate = B.closesAt !== null ? dateRo(B.closesAt) : '';
  const bingoOpenDate = B.opensAt !== null ? dateRo(B.opensAt) : '';
  const bingoTile: NextTile = {
    key: 'bingo', href: '#bingo', title: 'Bingo',
    text: bingoSoon ? (bingoOpenDate ? `Se deschide pe ${bingoOpenDate}` : 'Se deschide în curând')
      : bingoOpen
      ? (isSub || isNonsub) && saved !== null
        ? (bingoDate ? `Linia ta e salvată · o poți schimba până pe ${bingoDate}` : 'Linia ta e salvată')
        : (bingoDate ? `Alege-ți linia până pe ${bingoDate}` : 'Alege-ți linia')
      : saved !== null && !isOut ? `${hits} / 5 întâmplate` : 'Alegerile s-au închis',
  };
  const voteText = !round ? '' : roundOpen
    ? (myVote ? `Runda ${round.number} · ai votat · se închide în ` : `Runda ${round.number} · se închide în `)
    : `Runda ${round.number} s-a închis · urmează una nouă`;
  const voteClock = round && roundOpen ? roundLeft : undefined;
  const wheelTile: NextTile = {
    key: 'wheel', href: '#roata', title: 'Roata lui Lucky',
    text: spins > 1 ? `Ai ${spins} rotiri` : spins === 1 ? 'Ai 1 rotire'
      : readyAt !== null && watched >= NEED ? `Următoarea ${wheelWhen(readyAt, s.now)}`
      : readyAt !== null ? `Mai ai ${count(NEED - watched, 'minut', 'minute')} în chat · rotire ${wheelWhen(readyAt, s.now)}`
      : `Mai ai ${count(NEED - watched, 'minut', 'minute')} în chat pentru o rotire`,
  };
  const nextTiles: NextTile[] = !live || loading ? [] : isOut
    ? [
        { key: 'login', action: 'login', title: 'Conectează-te cu Twitch', text: 'Pentru bingo, vot, roată și contribuția ta' },
        bingoTile,
        ...(round ? [{ key: 'vote', href: '#vote', title: 'Votul abonaților', text: voteText, clock: voteClock }] : []),
      ]
    : isNonsub
    ? [
        bingoTile,
        wheelTile,
        { key: 'vote', href: '#vote', title: 'Votul abonaților', text: round && roundOpen ? `Cu un sub votezi și tu · runda ${round.number}` : 'Cu un sub votezi și tu' },
      ]
    : [
        wheelTile,
        ...(round ? [{ key: 'vote', href: '#vote', title: 'Votul abonaților', text: voteText, clock: voteClock }] : []),
        bingoTile,
      ];

  const sug = s.suggestion;

  return {
    testMode: !!d.testMode,
    testText: d.testMode ? `Date de probă, până la ${timeRo(d.testMode.until)}.` : '',
    showSnow: s.showSnow,
    dd, hh, mm, ss, navClock: `${dd}:${hh}:${mm}:${ss}`, tickerTwice,
    isLive: live, pops: live ? d.pops : [],
    statusText: loading ? (retrying ? 'REÎNCERCĂM' : 'SE ÎNCARCĂ') : live ? 'LIVE' : upcoming ? 'ÎNCEPE CURÂND' : 'ÎNCHEIAT',
    liveBg: live ? '#D5162B' : '#2A3445',
    timerLabel: loading ? (retrying ? 'Fără conexiune' : 'Se încarcă…') : live ? 'Timp rămas' : upcoming ? 'Începe în' : 'Timpul a expirat',
    isEnded: !loading && ended,
    endedText: 'Maratonul s-a încheiat. Mulțumim!',
    timerLabelUp: loading ? (retrying ? 'REÎNCERCĂM' : 'SE ÎNCARCĂ') : live ? 'TIMP RĂMAS' : upcoming ? 'ÎNCEPE ÎN' : 'ÎNCHEIAT',
    endDateText,
    hasDouble: !ended && (doubleNow || doubleSoon), doubleText, doubleNow, doubleSponsor: d.doubleSponsor ?? '',
    isFrozen: live && d.pausedUntil !== null && d.pausedUntil > s.now,
    frozenText: live && d.pausedUntil !== null && d.pausedUntil > s.now
      ? `până pe ${dateRo(d.pausedUntil)}, la ${timeRo(d.pausedUntil)}.` : '',
    subsText: fmtInt(subs),
    nextGoalText: fmtInt(nextMark) + ' €',
    nextGoalTitle: d.goals[nextIdx]?.title ?? '',
    raisedText: d.raised,
    progressPct: progress.toFixed(1) + '%',
    progressLabel: fmtInt(Math.floor(raised)) + ' / ' + fmtInt(nextMark) + ' €',
    progressAria: `Spre următorul milestone: ${fmtInt(Math.floor(raised))} din ${fmtInt(nextMark)} €`,
    goals, unlockedCount, totalGoals: goals.length, board, boardTabs, boardLabelledBy: 'tab-board-' + tab,
    boardEmpty: board.length === 0,

    isOut, isNonsub, isSub, isIn: !isOut,
    nextOn: nextTiles.length > 0, nextTiles,
    viewerName: s.viewerName,
    viewerInitial: (s.viewerName.charAt(0) || 'V').toUpperCase(),
    chipLabel: `Conectat ca ${s.viewerName}. Deconectează-te`,
    badgeText: isSub ? 'ABONAT' : 'URMĂRITOR',
    badgeBg: isSub ? 'var(--ice)' : '#1A2230',
    badgeColor: isSub ? '#04101A' : '#AEB8C7',

    hasRound: round !== null, roundLabel, roundLeft,
    voteSub: round ? (roundOpen ? `Runda ${round.number} · câștigătoarea se face live` : `Runda ${round.number} s-a închis · urmează una nouă`) : 'Prima rundă se deschide odată cu maratonul.',
    challenges, voteHint, voteTabs,
    upNext: d.upNext, completed: d.completed,
    tabOpen: vt === 'open', tabNext: vt === 'next', tabDone: vt === 'done',

    prizes, wheelTransform: `rotate(${s.wheelDeg}deg)`, spinning,
    flakesNote,
    spinsText: spins > 1 ? `Ai ${spins} rotiri` : spins === 1 ? (s.bonusSpins > 0 ? 'Ai 1 rotire bonus' : 'Ai 1 rotire')
      : readyAt !== null ? 'Ai învârtit' : '',
    // Owner, 16 Dec 2026: no minutes counter or snowflakes; the note under it says what's left.
    hasSpinsText: !isOut && (spins > 0 || readyAt !== null),
    spinLabel: isOut ? 'Conectează-te ca să învârți' : spinning ? 'Se învârte…' : spins > 0 ? 'Învârte roata'
      : readyAt !== null ? `Revino ${wheelWhen(readyAt, s.now)}` : 'Mai stai puțin!',
    bonusText: s.bonusSpins > 0 ? `Ai ${s.bonusSpins === 1 ? '1 rotire bonus' : s.bonusSpins + ' rotiri bonus'} din coduri secrete.` : '',
    hasBonus: s.bonusSpins > 0,
    pointsText: pointsLine(s.codePoints),
    hasPoints: s.codeFlash && !!pointsLine(s.codePoints),
    picks: isOut ? [] : s.picks,
    hasPicks: !isOut && s.picks.length > 0,
    codeLen: s.codeInput.normalize('NFD').replace(/[^A-Za-z0-9]/g, '').length,
    spinClass: isOut ? 'btn-twitch' : spins > 0 || spinning ? 'btn-red' : 'btn-ghost',
    hasResult,
    resultTitle: hasResult && res !== null ? (isLose ? 'Data viitoare!' : 'Ai câștigat: ' + (d.prizes[res]?.[1] ?? '')) : '',
    resultNote: isLose ? 'Următoarea rotire, peste 24 de ore.' : 'Primești premiul pe stream.',
    recentWins: d.recentWins,

    // The open mobile menu sits under the toast, so the toast waits.
    toastOn: toastOn && !s.menu, toastEyebrow, toastText, toastColor, toastBorder,

    bingo, isBingo, bingoOpen, bingoClosed: bingoDone, bingoStatus, bingoNote,
    bingoLines,
    bingoCount: bingoSoon ? 'În curând' : bingoOpen ? (pick.length === lineLen ? 'Linie aleasă' : 'Alege o linie') : `${hits} / ${saved?.length || lineLen} întâmplate`,
    bingoPlayers: B.players === 1 ? '1 jucător' : `${fmtInt(B.players)} jucători`,
    bingoBtn, bingoBtnClass, bingoPrize: prize,
    bingo2, myLine, hasLine: myLine.length > 0, noLine: myLine.length === 0,
    lineName: lineIdx >= 0 ? `Linia ta · ${lineDefs[lineIdx].name}` : 'Linia ta',
    lineHits: `${lineHits} din ${myLine.length || lineLen}`, bingoSide: lineLen,
    bingoPrizeUrl: B.prize && !B.prize.startsWith('[') ? safeUrl(B.prizeUrl) : null,
    bingoPrizeName: B.prize && !B.prize.startsWith('[') ? B.prize.charAt(0).toUpperCase() + B.prize.slice(1) : 'Se anunță în curând',
    // «· de la X», unless the prize already names X («Căști HyperX …» from HyperX).
    bingoPrizeBy: B.prizeSponsor && !(B.prize ?? '').toLowerCase().includes(B.prizeSponsor.toLowerCase()) ? `· de la ${B.prizeSponsor}` : '',
    hasBingoWinner: !!B.winners?.length,
    bingoWinnerLabel: (B.winners?.length ?? 0) > 1 ? 'Câștigători' : 'Câștigător',
    bingoWinners: (B.winners ?? []).map((w) => w.name).join(', '),
    bingoClose: bingoSoon ? (openText || 'în curând') : bingoOpen ? (closeText || 'se anunță pe stream') : closeText,
    bingoCloseLabel: bingoSoon ? 'Se deschide' : bingoOpen ? (closeText ? 'Poți schimba linia până pe' : 'Alegerile se închid') : 'Alegerile s-au închis pe',
    bingoPlayersLong: B.players === 1 ? '1 jucător' : count(B.players, 'jucător', 'jucători'),

    suggestForm: isSub && !s.suggestDone,
    suggestSent: isSub && s.suggestDone,
    suggestLocked: !isSub,
    suggestLockText: isOut ? 'Conectează-te și abonează-te ca să propui provocări' : 'Abonează-te ca să propui provocări',
    suggestLen: sug.length,


    // Comunitatea
    hasNow: nowText !== '', nowText, nowLabel: d.now?.note ? 'Acum' : 'Acum pe stream',
    legendsDon, legendsGifts, legendsBits,
    hasLegends: legendsDon.length + legendsGifts.length + legendsBits.length > 0,
    todayBig, todayLine, recentFeed, hasRecent: recentFeed.length > 0,
    loyalRows, hasLoyal: loyalRows.length > 0,
    togetherHours: fmtInt(tHours) + ' h', togetherPct,
    togetherNext: tNext ? `Următorul: ${tNext.title} la ${fmtInt(tNext.hours)} h` : tGoals.length ? 'Toate obiectivele comunitare sunt deblocate!' : '',
    togetherGoals: tGoals.map((g) => ({ title: g.title, hours: fmtInt(g.hours) + ' h', done: g.done, current: g === tNext })),
    mineStats, mineBadges: (L?.badges ?? []).map((b) => badgeLabels[b] ?? b),
    mineNote: !M ? '' : M.seconds > 0 ? 'Mulțumim!' : '',


    menuOpen: s.menu,
    menuClosed: !s.menu,
    menuExpanded: bool(s.menu),


    // ---- Layout v2 ----
    navShort: `${dd}:${hh}:${mm}`,
    heroRecent, hasHeroRecent: heroRecent.length > 0, noHeroRecent: heroRecent.length === 0,
    chipOn: chip !== null, chipTime: chip?.time ?? '', chipUser: chip?.user ?? '', chipWhat: chip?.what ?? '',
    bubbleOn: s.bubble !== null, bubbleUser: s.bubble?.user ?? '', bubbleWhat: s.bubble?.what ?? '',
    bubbleTime: s.bubble?.time ?? '', bubbleText: s.bubble?.text ?? '', bubbleAccent: s.bubble?.accent ?? 'var(--ice)',
    bubbleSay: s.bubble ? `${s.bubble.user}, ${s.bubble.what}, ${s.bubble.time}: ${s.bubble.text}` : '',
    bubbleQueueOn: s.bubbleQueue > 0, bubbleQueueText: `încă ${s.bubbleQueue}`,
    bubbleNextLabel: `Următoarea reacție (încă ${s.bubbleQueue} în așteptare)`,
    fxA: fxOn && s.fx % 2 === 1, fxB: fxOn && s.fx % 2 === 0, popText: s.bubble?.time ?? '',
    calcOpts: calcOptions.map((o, i) => ({ i, label: o.label, on: i === calcI })),
    calcAdd: words(calcSec), calcFun: calcOptions[calcI].fun, calcAt: calcAtOn ? rClock(r! + calcSec) : '', calcAtOn,
    calcDouble: doubleNow,
    calcNote, hasCalcNote: calcNote !== '',
    calcSub: live || loading ? 'Alege și vezi unde ajunge timerul.' : upcoming ? 'Alege și vezi cât adaugă după start.' : 'Alege și vezi cât adaugă.',
    myBadges, myBadgesCount: `${myBadges.filter((b) => b.earned).length} din ${myBadges.length}`,
    tipOn: tip !== null, tipLabel: tip ? `${tip.label.toUpperCase()}${tip.earned ? ' · câștigată' : ` · ${tip.note}`}` : '',
    tipHow: tip?.how ?? '', tipWho: tip?.who ?? '',
    mineHead: s.mine ? `+${duration(s.mine.seconds)}` : '',
    mineLine: s.mine ? [
      ...(s.mine.subs + s.mine.gifts ? [count(s.mine.subs + s.mine.gifts, 'sub', 'subs')] : []),
      ...(s.mine.donated ? [`${fmtInt(s.mine.donated)} €`] : []),
      ...(s.mine.bits ? [count(s.mine.bits, 'bit', 'biți')] : []),
      `${count(s.loyalty?.hours ?? 0, 'oră', 'ore')} în chat`,
      `${count(s.loyalty?.streak ?? 0, 'zi', 'zile')} la rând`,
    ].join(' · ') : '',
    togetherOf: tNext ? `din ${fmtInt(tNext.hours)} h` : '',
    togetherBar: tNext ? Math.max(0, Math.min(100, Math.round((tHours / tNext.hours) * 100))) + '%' : '100%',
    togetherAt: tNext ? `La ${fmtInt(tNext.hours)} h: ${tNext.title.charAt(0).toLowerCase()}${tNext.title.slice(1)}` : tGoals.length ? 'Toate obiectivele comunitare sunt deblocate!' : '',
    more: s.more,
    moreFeed: s.more.feed, moreLoyal: s.more.loyal, moreGoals: s.more.goals, moreDays: s.more.days, morePrizes: s.more.prizes,
    moreFeedLabel: s.more.feed ? 'Arată mai puțin' : 'Vezi tot', moreLoyalLabel: s.more.loyal ? 'Arată mai puțin' : 'Vezi tot',
    moreGoalsLabel: s.more.goals ? 'Ascunde lista' : `Toate cele ${N}`, moreDaysLabel: s.more.days ? 'Arată mai puțin' : `Toate cele ${ADVENT_DAYS} de zile`,
    morePrizesLabel: s.more.prizes ? 'Ascunde premiile' : 'Vezi toate premiile',
    moreFeedPressed: bool(s.more.feed), moreLoyalPressed: bool(s.more.loyal), moreGoalsPressed: bool(s.more.goals),
    moreDaysPressed: bool(s.more.days), morePrizesPressed: bool(s.more.prizes),
    trackCols: `repeat(${Math.max(1, N)}, minmax(0, 1fr))`, trackWinCols: `repeat(${Math.max(1, W)}, minmax(0, 1fr))`,
    track, trackWin, trackFill: fillW.toFixed(2) + '%', trackLeft: lineL.toFixed(2) + '%', trackRight: lineR.toFixed(2) + '%', segs,
    goalsHead: `${happenedCount} din ${N} făcute.`,
    goalsPhone: `${happenedCount} din ${N} făcute${pending ? ` · ${pending.no} urmează live` : ''}`,
    goalsLast: N ? fmtInt(d.goals[N - 1].threshold) + ' €' : '',
    hasNextGoal: nextGoal !== null, allGoalsDone: N > 0 && nextGoal === null,
    nextTag: nextGoal ? `URMĂTORUL · ${pad(unlockedCount + 1)}` : '', nextNoTitle: nextGoal ? `${pad(unlockedCount + 1)} · ${splitGoal(nextGoal.title)[0]}` : '',
    nextTitle: nextGoal ? splitGoal(nextGoal.title)[0] : '', nextDesc: nextGoal ? splitGoal(nextGoal.title)[1] : '',
    hasNextDesc: !!nextGoal && splitGoal(nextGoal.title)[1] !== '', nextAmount: nextGoal ? fmtInt(nextGoal.threshold) + ' €' : '',
    nextBar: progress.toFixed(1) + '%',
    nextOf: nextGoal ? `${fmtInt(Math.floor(raised))} € din ${fmtInt(nextGoal.threshold)} €` : '',
    nextLeft: nextGoal ? `mai sunt ${fmtInt(Math.max(0, Math.ceil(nextGoal.threshold - raised)))} €` : '',
    nextLeftCap: nextGoal ? `Mai sunt ${fmtInt(Math.max(0, Math.ceil(nextGoal.threshold - raised)))} €` : '',
    nextSponsor: nextGoal?.sponsor ? `Prezentat de ${nextGoal.sponsor}` : '',
    hasPending: pending !== null, pendingTitle: pending ? `${pending.no} · ${pending.title}` : '',
    pendingRest: pendingWhen ? ` e deblocat și se face live ${pendingWhen}.` : ' e deblocat și urmează live.',
    pendingShort: pending ? ` · ${pending.no} e deblocat și urmează live` : '',
    clips, hasClips: clips.length > 0, noClips: clips.length === 0, hasMoreClips: clips.length > 3,
    moreClips: s.more.clips, moreClipsPressed: bool(s.more.clips), moreClipsLabel: s.more.clips ? 'Arată mai puțin' : `Toate clipurile (${clips.length})`,
    slices, prizeGroups, prizeTotal: d.prizes.length,
    advent, adventFrom: dayFrom,

    // Demo panel (?demo)
    demo: s.demo,
    demoOut: bool(isOut), demoNonsub: bool(isNonsub), demoSub: bool(isSub),
    demoLive: bool(live), demoUpcoming: bool(!live),
    demoSnow: bool(s.showSnow),
    demoSnowLabel: s.showSnow ? 'Pornită' : 'Oprită',
  };
}

export type Vals = ReturnType<typeof derive>;
