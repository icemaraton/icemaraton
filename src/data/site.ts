// Site configuration: links, sponsors and the still-open placeholders.
// Values in [BRACKETS] are waiting on the owner (see CLAUDE.md, "Open").
// "#" links are placeholders too.

export const site = {
  channel: 'icemanlucky',
  links: {
    twitch: 'https://twitch.tv/icemanlucky',
    subscribe: 'https://twitch.tv/subs/icemanlucky',
    discord: 'https://discord.gg/GKQfQNHvUH',
    /** TipeeeStream donation page (account icemanlucky; euros only, see CLAUDE.md). */
    donate: 'https://www.tipeeestream.com/icemanlucky/donation',
    youtube: 'https://www.youtube.com/@icemanlucky',
    tiktok: 'https://www.tiktok.com/@icemanlucky',
    kick: 'https://kick.com/icemanlucky',
    /** WhatsApp channel (shared on Discord, 16 Dec 2026). */
    whatsapp: 'https://whatsapp.com/channel/0029VbDXWHI9Bb5sMomKcq1J',
    instagram: 'https://www.instagram.com/icemanluckyofficial/',
    /** "Vezi clipul" links on completed challenges. */
    clip: '#',
  },
  /**
   * The two sponsor levels (no main sponsor since 11 Dec 2026). Used only until sponsors are
   * saved on /mod → Sponsori (DB tiers: 'partner' = Sponsori, 'supporter' = Parteneri).
   *   Sponsori: 3 (owner, 16 Dec 2026), logos under the title and on the wall.
   *   Parteneri: any number, smaller logos on the wall.
   * logo: a file in public/sponsors/ (SVG or PNG, ideally all-white on transparent);
   * without one the name is shown in a logo box.
   */
  partners: [
    { name: '[Sponsor 1]', role: 'Premii roată', url: '#', logo: '' },
    { name: '[Sponsor 2]', role: 'Milestones', url: '#', logo: '' },
    { name: '[Sponsor 3]', role: 'Ora dublă', url: '#', logo: '' },
  ] as { name: string; role: string; url: string; logo: string }[],
  supporters: Array.from({ length: 6 }, () => ({ name: '', url: '#', logo: '' })) as { name: string; url: string; logo: string }[],
  /**
   * Phase 2 backend (Supabase project "icemaraton", Frankfurt).
   * The publishable key is meant to be public: row level security decides
   * what it can read, and it can't write anything. Never put the secret /
   * service_role key in this repo.
   */
  supabase: {
    url: 'https://yvbxtsuddjqqoogdoqrx.supabase.co',
    publishableKey: 'sb_publishable_6pIaWU842o20RFTazgtv4w_a3joVlhS',
    /**
     * Turn on once the Twitch app is registered and its keys are saved in
     * Supabase (Authentication → Providers → Twitch). Until then the login
     * buttons say it's coming soon.
     */
    twitchLogin: true,
  },
  contactEmail: '[EMAIL CONTACT]',
  endDate: '[DATA FINALĂ]',
  bingoPrize: '[PREMIU]',
};
