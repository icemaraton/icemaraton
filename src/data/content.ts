// Fixed page content that doesn't come from the database.

import type { BoardTab, Goal, Prize, TickerItem } from './types';

export const boardUnits: Record<BoardTab, string> = { donations: '€', gifts: 'subs', bits: 'biți', hours: 'ore' };
export const boardTabs: [BoardTab, string][] = [['donations', 'Donatori'], ['gifts', 'Subs dăruite'], ['bits', 'Biți'], ['hours', 'Ore văzute']];

/** Ticker while nothing has happened yet. */
export function placeholderTicker(startText: string): TickerItem[] {
  return [
    { time: '--:--', user: 'ICEMARATON', what: `începe pe ${startText}`, color: '#7D8899' },
    { time: '--:--', user: 'Pregătește-te', what: 'fiecare donație și fiecare sub adaugă timp', color: '#7D8899' },
    { time: '--:--', user: 'Discord', what: 'anunțurile apar acolo primele', color: '#7D8899' },
  ];
}

/** Where the "+time" chips sit above the scoreboard, and when each one rises. */
export const popSlots = [
  { left: '6%', delay: '0s' },
  { left: '58%', delay: '1.4s' },
  { left: '30%', delay: '2.8s' },
  { left: '78%', delay: '4.2s' },
  { left: '16%', delay: '5.6s' },
  { left: '46%', delay: '7s' },
];

/** Goals and prizes as seeded in the database; used for the first paint. */
export const defaultGoals: Goal[] = [
  ['Baby Food Roulette – degustare de 3 piureuri pentru bebeluși, cu ochii închiși', 125],
  ['Left Hand Gaming – o oră de gaming folosind mâna non-dominantă', 250],
  ['Weird Food Combo – chat-ul alege 5 combinații ciudate de ingrediente pe care le guști', 375],
  ['Challenge EASY ales de chat', 500],
  ['Gaming with Oven Mitts – o oră de gaming cu mănuși de bucătărie', 625],
  ['MasterChef Iceman – prepari o pizza de la zero și o mănânci', 750],
  ['Challenge EASY ales de chat', 875],
  ['LEE SIN COSPLAY – transformare completă în Lee Sin de Romania', 1000],
  ['Blind Taste Test – 10 produse misterioase din supermarket, ghicești ce sunt', 1125],
  ['Challenge EASY ales de chat', 1250],
  ['Blindfold Gaming – joci un joc simplu cu ochii acoperiți, iar mods îți dă indicații vocale', 1375],
  ['Story time cu IceDad', 1500],
  ['Challenge EASY ales de chat', 1625],
  ['Chopstick Challenge – mănânci un meniu întreg folosind doar bețișoare chinezești', 1750],
  ['Tortilla challenge cu Ramo sau Teo', 1875],
  ['Challenge MEDIUM ales de chat', 2000],
  ['Artist for a Day – desenezi 5 membri ai comunității în stil caricatură', 2125],
  ['Dance Roulette – chat-ul alege 5 melodii random și trebuie să improvizezi câte un dans pentru fiecare', 2250],
  ['Memory Challenge – chat-ul îți arată 20 de obiecte timp de 30 de secunde, apoi trebuie să-ți amintești cât mai multe', 2375],
  ['Challenge MEDIUM ales de chat', 2500],
  ['Challenge HARD ales de chat', 2750],
  ['Karaoke Night – o oră de karaoke cu melodii alese de chat', 2875],
  ['1v1 Tournament – IML vs chat-ul cu reward', 3000],
  ['Mystery Object Challenge – cu ochii închiși, trebuie să identifici 10 obiecte din casă doar prin atingere', 3125],
  ['Challenge MEDIUM ales de chat', 3250],
  ["Golden game – Duo cu finu' (iKLD)", 3500],
  ['Challenge MEDIUM ales de chat', 3750],
  ['ICEMANLUCKY AWARDS – gală live cu premii pentru comunitate, categorii amuzante, nominalizări și discursuri', 4000],
  ['One-Course MasterChef – prepari un fel de mâncare ales de chat pe care nu l-ai făcut niciodată', 4125],
  ['Challenge HARD ales de chat', 4250],
  ['Two Truths and a Lie – spui 10 seturi de câte 3 afirmații despre tine, iar chat-ul trebuie să ghicească minciuna', 4375],
  ['Challenge HARD ales de chat', 4500],
  ['50 LEI COOKING CHALLENGE – faci un meniu complet cu maximum 50 lei', 4625],
  ['IcemanLucky Podcast – o oră de podcast live în care chat-ul stabilește subiectele și întrebările', 4750],
  ['Challenge HARD ales de chat', 4875],
  ['THE ICEMANLUCKY REAL LIFE QUEST', 5000],
].map(([title, threshold]) => ({ title: title as string, threshold: threshold as number }));

export const prizeColors = ['#F2F5FA', 'var(--ice)', '#F2F5FA', '#FFFFFF', '#F2F5FA', 'var(--ice)', '#F2F5FA', '#8C97A8'];

export const defaultPrizes: Prize[] = [
  ['+5 min', '+5 minute pe cronometru'], ['VIP 24h', 'VIP pe chat 24 de ore'],
  ['Shoutout', 'Shoutout live pe stream'], ['Sub cadou', 'Un sub cadou de la Iceman'],
  ['Alegi jocul', 'Alegi următorul joc'], ['O colindă', 'Iceman îți cântă o colindă'],
  ['Îngheți timpul', 'Îngheți cronometrul 5 minute'], ['Mai încearcă', 'Mai încearcă'],
].map(([s, f], i) => [s, f, prizeColors[i]] as Prize);

// The bingo card is written by moderators on /mod (3×3, 4×4 or 5×5); nothing in code defines it.

// Partners and supporters now live in src/data/site.ts (site.partners, site.supporters).

// ---- Layout v2 ---------------------------------------------------------------

/** «Cum adaugi timp» chips in the timer card (owner's rates, 23 Nov 2026). */
export const rateChips: [string, string][] = [
  ['1 €', '+6 min'], ['Tier 1 / Prime', '+6 min'], ['Tier 2', '+12 min'],
  ['Tier 3', '+18 min'], ['Gift sub', '+6 min'], ['400 biți', '+4 min'],
];

/** «Alerte troll» (owner, 19 Dec 2026): TipeeeStream alerts that play on stream at these donation
 *  amounts. Information only: not on the OBS overlay, not in the «Donează și alegi» queue. */
export const trollAlerts: [string, string][] = [
  ['1 €', 'You suk'], ['2 €', 'Dă-mi un pwp'], ['3 €', 'Jump scare'], ['4 €', 'Smoke troll'],
  ['6 €', 'Mexicano'], ['10 €', 'Alege champ + Mexicano troll'],
  ['20 €', 'Alegi cum îmi face ChatGPT coach'], ['25 €', 'Alege 3 campioni'], ['40 €', 'Alege 5x champ'],
  ['50 €', 'Bormașina Stresu țipă'], ['100 €', 'MEGA scream'],
];

/** The one that stands out above the «Alerte troll» list, site and OBS piece (owner, 26 Dec 2026).
 *  `price`: the same bar on «Donează și alegi» («Camera de control»), for the task at that amount.
 *  No shop words («Super ofertă» was «too much of a sellout»). */
export const trollHot = { tag: 'Legendar', price: 100, amount: '100 €', text: 'Alegi 15 campioni' };

/** «Cât adaugi tu?»: what each choice adds (seconds) and a light equivalent (approved in the mockup). */
export const calcOptions: { label: string; seconds: number; fun: string }[] = [
  { label: '5 €', seconds: 1800, fun: 'cam un meci ranked' },
  { label: '10 €', seconds: 3600, fun: 'două meciuri și o cafea' },
  { label: '25 €', seconds: 9000, fun: 'un film de Crăciun, cu tot cu reclame' },
  { label: 'Sub T1', seconds: 360, fun: 'două colinde, cântate prost' },
  { label: 'Sub T3', seconds: 1080, fun: 'o pauză de masă cu sarmale' },
  { label: '5 gift', seconds: 1800, fun: 'cam un meci ranked' },
];

/**
 * Iceman's bubble: the six groups moderators fill on /mod. The site never
 * ships lines in his voice; a group with fewer than 5 lines uses FALLBACK_LINE.
 */
export const lineGroups: { id: import('./types').LineGroup; name: string; when: string }[] = [
  { id: 'sub', name: 'Sub (Tier 1 / Prime)', when: 'Nou sau reînnoit.' },
  { id: 'sub23', name: 'Sub Tier 2 / 3', when: 'Tier 2 sau 3.' },
  { id: 'gift', name: 'Subs cadou', when: 'Unul sau mai multe.' },
  { id: 'donSmall', name: 'Donație mică', when: 'Sub prag.' },
  { id: 'donBig', name: 'Donație mare', when: 'De la prag în sus.' },
  { id: 'bits', name: 'Biți', when: 'Orice cheer.' },
];
export const MIN_LINES = 5;
export const MAX_LINE = 70;
export const FALLBACK_LINE = 'Mersi, {nume}!';

/** Badge tiers (Badges.dc.html): 1 bronz … 5 prismă. Rules match private.loyalty. */
export type BadgeTier = 'bronze' | 'silver' | 'gold' | 'plat' | 'prism';
export const badgeIcons = {
  star: 'M12 3l2.6 5.6 6.1.7-4.5 4.2 1.2 6L12 16.6 6.6 19.5l1.2-6-4.5-4.2 6.1-.7z',
  moon: 'M20 14.5A8 8 0 1 1 9.5 4a6.5 6.5 0 0 0 10.5 10.5z',
  clock: 'M12 3a9 9 0 1 0 0 18a9 9 0 1 0 0-18M12 7v5l3 2',
  bolt: 'M13 2L4 14h7l-1 8 9-12h-7z',
};
export const badgeDefs: { id: string; label: string; tier: BadgeTier; icon: keyof typeof badgeIcons; how: string }[] = [
  { id: 'og', label: 'Ziua 1 OG', tier: 'bronze', icon: 'star', how: 'În chat pe 19 sau 20 decembrie.' },
  { id: 'h10', label: '10 ore', tier: 'bronze', icon: 'clock', how: '10 ore în chat.' },
  { id: 'night', label: 'Tura de noapte', tier: 'silver', icon: 'moon', how: 'O oră în chat între 00:00 și 06:00.' },
  { id: 'streak7', label: 'Serie de 7 zile', tier: 'gold', icon: 'bolt', how: '7 zile la rând în chat.' },
  { id: 'h50', label: '50 de ore', tier: 'plat', icon: 'clock', how: '50 de ore în chat.' },
  { id: 'h100', label: '100 de ore', tier: 'prism', icon: 'clock', how: '100 de ore în chat.' },
];
/** [accent, tint, text] per tier. Platinum is teal-green; prism uses the gradient below. */
export const tierColors: Record<BadgeTier, [string, string, string]> = {
  bronze: ['#C98A5B', 'rgba(201,138,91,0.14)', '#E3B08A'],
  silver: ['#C9D1DB', 'rgba(201,209,219,0.10)', '#E6EBF1'],
  gold: ['#E6C46A', 'rgba(230,196,106,0.12)', '#F2D98E'],
  plat: ['#5FDDBF', 'rgba(95,221,191,0.12)', '#A6F0DD'],
  prism: ['#C3B8FF', 'rgba(169,184,255,0.10)', '#E2DAFF'],
};
/** One smooth cool gradient: no hard stripes, no rainbow order, no white glare. */
export const PRISM = 'linear-gradient(135deg, #9FE8FF 0%, #A9B8FF 30%, #E2B6FF 52%, #FFD6C2 74%, #C8FFE9 100%)';
/** Legend and Fidelii ranks: 1 prism, 2 gold, 3 silver, 4 bronze, then grey. */
export const rankColors = ['prism', '#E6C46A', '#C9D1DB', '#C98A5B', '#6B7689'];

/**
 * Advent calendar defaults: 22 days from the start (20 Dec 2026 → 10 Jan 2027).
 * Only fixed dates are named here (by calendar date, Romania); moderators add
 * what's scheduled, the clip of each day and sponsors on /mod.
 */
export const ADVENT_DAYS = 22;
export const adventDates: Record<string, string> = { '12-24': 'Ajunul', '12-25': 'Crăciun', '12-31': 'Revelion live', '01-01': 'Anul Nou' };
/** Days drawn with the fir tree (Ajunul, Crăciun). */
export const adventTree = ['12-24', '12-25'];

/** OBS overlay pieces (?part=…): one Browser Source each, placed per scene by Iceman.
    w × h = the Browser Source size that fits the piece at ?scale=1 (measured in ?demo). */
// «Momentele», «Ninsoarea» and «Ore împreună» were deleted (owner, 24 Nov); an old ?part= link for them loads an empty page.
export const overlayPieces: { id: string; label: string; what: string; w: number; h: number; key?: boolean }[] = [
  { id: 'timer', label: 'Cronometrul', what: 'Timpul rămas.', w: 340, h: 130 },
  { id: 'goal', label: 'Următorul milestone', what: 'Ce urmează și cât mai e.', w: 430, h: 180 },
  { id: 'day', label: 'Obiectivul zilei', what: 'Donațiile de azi, de la 00:00. Se oprește cât timpul e înghețat.', w: 430, h: 170 },
  { id: 'bubble', label: 'Balonul', what: 'Replica, lângă cameră. &tail=right: coada în dreapta.', w: 340, h: 200 },
  { id: 'vote', label: 'Votul live', what: 'Cât e deschis votul.', w: 400, h: 330 },
  { id: 'code', label: 'Codul secret', what: 'Când arătați un cod. Link privat.', w: 460, h: 170, key: true },
  { id: 'promo', label: 'Linia sponsorului', what: 'Un sponsor, la 10 minute.', w: 520, h: 60 },
  { id: 'sponsors', label: 'Sponsorii', what: 'Câte un sponsor, la 12 secunde.', w: 540, h: 200 },
  { id: 'top', label: 'Top 1', what: 'Locul 1: donații, subs dăruite, biți, ore în chat.', w: 360, h: 316 },
  { id: 'trolls', label: 'Alerte troll', what: 'Sumele care pornesc o alertă. Doar informativ.', w: 270, h: 270 },
  { id: 'draw', label: 'Tragerea la sorți', what: 'Tombola și bingo. Are sunet.', w: 960, h: 540 },
];
