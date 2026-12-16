// Wheel «Self timeout» (migration 20270101280000, owner 16 Dec 2026): the database calls this (x-cron-secret) right
// after a spin lands on the slice, and every minute while one waits. It times the viewer out in Twitch chat for 10
// minutes with the streamer's token and reports back; a success marks the win given, a failure leaves it in «De dat».
//   POST /wheel-timeout  → { sent, error? }
// Needs moderator:manage:banned_users (the streamer reconnects once on /mod). Deployed with verify_jwt = false.

import { admin, BAN_SCOPE, broadcasterToken, cors, getConfig, helix, json, safeEqual } from '../_shared/twitch.ts';

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'method' }, 405);

  const db = admin();
  const cfg = await getConfig(db);
  const cron = req.headers.get('x-cron-secret') ?? '';
  if (!cfg.cron_secret || !safeEqual(cron, cfg.cron_secret)) return json({ error: 'forbidden' }, 403);

  const { data: plan, error } = await db.rpc('wheel_timeout_plan');
  if (error) { console.error('wheel-timeout plan', error); return json({ error: 'failed' }); }
  const p = plan as { items: { spin: number; user: string }[]; seconds: number; reason: string };
  if (!p.items.length) return json({ sent: 0 });

  let token = '', bid = '';
  try {
    const t = await broadcasterToken(db, cfg);
    if (!t.scopes.includes(BAN_SCOPE)) throw new Error('no_scope');
    token = t.access_token; bid = t.user_id;
  } catch (e) {
    const code = e instanceof Error && e.message === 'no_scope' ? 'no_scope' : 'not_connected';
    await db.rpc('wheel_timeout_done', { p: p.items.map((i) => ({ spin: i.spin, ok: false, error: code })) });
    return json({ sent: 0, error: code });
  }

  const out: { spin: number; ok: boolean; error?: string }[] = [];
  for (const i of p.items) {
    const r = await helix(`/moderation/bans?broadcaster_id=${bid}&moderator_id=${bid}`, token, {
      method: 'POST',
      body: JSON.stringify({ data: { user_id: i.user, duration: p.seconds, reason: p.reason } }),
    });
    if (r.ok) out.push({ spin: i.spin, ok: true });
    else {
      console.warn('wheel-timeout', r.status, await r.text());
      out.push({ spin: i.spin, ok: false, error: `twitch_${r.status}` });
    }
  }
  await db.rpc('wheel_timeout_done', { p: out });
  return json({ sent: out.filter((o) => o.ok).length });
});
