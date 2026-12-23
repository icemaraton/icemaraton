// Every 5 minutes (pg_cron → pg_net):
//   1. "Acum pe stream": save the channel's title and game, and the viewer
//      count when online (always, so the site shows them before the start).
//   2. Credit everyone in chat with 5 minutes of watch time. Subscribers earn
//      double snowflakes, so their sub status is looked up in batches of 100.
//      Only while the subathon is live and the stream is online.
//   3. Ask Twitch which EventSub webhooks are on (subs, bits, live, chat, points) and save the
//      missing ones for /mod's «Subs și biți» (migration 20270101550000).
// Deployed with verify_jwt = false; the cron call is checked with the
// x-cron-secret header (secret kept in Vault).

import { admin, appToken, broadcasterToken, getConfig, helix, json, safeEqual } from '../_shared/twitch.ts';

const MINUTES = 5;
// The webhooks twitch-auth creates that the marathon can't do without.
const NEEDED = ['channel.subscribe', 'channel.subscription.message', 'channel.subscription.gift', 'channel.cheer',
  'channel.chat.message', 'stream.online', 'stream.offline', 'channel.channel_points_custom_reward_redemption.add'];

/** The NEEDED webhooks Twitch doesn't list as enabled for this streamer. */
async function missingWebhooks(userId: string): Promise<string[]> {
  const at = await appToken();
  const on = new Set<string>();
  let cursor = '';
  do {
    const r = await helix(`/eventsub/subscriptions?status=enabled${cursor ? `&after=${cursor}` : ''}`, at);
    if (!r.ok) throw new Error(`eventsub_${r.status}`);
    const j = await r.json();
    for (const s of j.data ?? []) if (s.condition?.broadcaster_user_id === userId) on.add(s.type);
    cursor = j.pagination?.cursor ?? '';
  } while (cursor);
  return NEEDED.filter((t) => !on.has(t));
}

Deno.serve(async (req) => {
  const db = admin();
  const cfg = await getConfig(db);
  if (!safeEqual(req.headers.get('x-cron-secret') ?? '', cfg.cron_secret)) return json({ error: 'forbidden' }, 403);

  if (!cfg.token) return json({ skipped: 'broadcaster not connected' });
  const t = await broadcasterToken(db, cfg);

  // 1. Title, game, viewers (a failure here never blocks the watch time).
  try {
    const [ch, st] = await Promise.all([
      helix(`/channels?broadcaster_id=${t.user_id}`, t.access_token),
      helix(`/streams?user_id=${t.user_id}`, t.access_token),
    ]);
    const c = ch.ok ? (await ch.json()).data?.[0] : null;
    const s = st.ok ? (await st.json()).data?.[0] : null;
    if (c) await db.rpc('save_stream_info', { p_title: c.title ?? null, p_game: c.game_name ?? null, p_viewers: s?.viewer_count ?? null, p_started_at: s?.started_at ?? null });
  } catch (e) {
    console.error('stream info', e);
  }

  // Twitch's side of the connection (a failure here never blocks the watch time; /mod says «neverificat» after 20 min).
  try {
    const { error } = await db.rpc('save_twitch_link', { p_missing: await missingWebhooks(t.user_id) });
    if (error) throw error;
  } catch (e) {
    console.error('twitch link', e);
  }

  // 2. Watch time.
  const { data: timer } = await db.from('timer').select('status, stream_online').eq('id', 1).maybeSingle();
  if (timer?.status !== 'live' || !timer.stream_online) return json({ skipped: 'not live' });

  // Everyone connected to chat.
  const chatters: { id: string; login: string; name: string; sub?: boolean }[] = [];
  let cursor = '';
  do {
    const r = await helix(`/chat/chatters?broadcaster_id=${t.user_id}&moderator_id=${t.user_id}&first=1000${cursor ? `&after=${cursor}` : ''}`, t.access_token);
    if (!r.ok) return json({ error: `chatters_${r.status}` }, 502);
    const j = await r.json();
    for (const c of j.data ?? []) chatters.push({ id: c.user_id, login: c.user_login, name: c.user_name });
    cursor = j.pagination?.cursor ?? '';
  } while (cursor);

  // Which of them are subscribed (100 ids per request).
  const subs = new Set<string>();
  for (let i = 0; i < chatters.length; i += 100) {
    const ids = chatters.slice(i, i + 100).map((c) => `user_id=${c.id}`).join('&');
    const r = await helix(`/subscriptions?broadcaster_id=${t.user_id}&${ids}`, t.access_token);
    if (r.ok) for (const s of (await r.json()).data ?? []) subs.add(s.user_id);
  }
  for (const c of chatters) c.sub = subs.has(c.id);

  const { data: credited, error } = await db.rpc('credit_watch_time', { p_viewers: chatters, p_minutes: MINUTES });
  if (error) return json({ error: error.message }, 500);
  return json({ credited, chatters: chatters.length, subs: subs.size });
});
