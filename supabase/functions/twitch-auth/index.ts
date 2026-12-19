// "Connect the streamer account": Iceman opens this once (button on /mod).
//   GET /twitch-auth            → redirect to Twitch to approve the scopes
//   GET /twitch-auth?code=…     → save his token in Vault, then (re)create the
//                                  EventSub webhooks for subs, gifts, bits, live,
//                                  title/game changes, channel-point check-ins and chat
//                                  (subscriber badges: resubs nobody shared)
// Only the broadcaster account set in private.settings is accepted.
// Deployed with verify_jwt = false (it's a browser redirect target).

import { admin, appToken, broadcasterToken, exchangeCode, getConfig, helix, hmacHex, json, page, safeEqual, SCOPES, twitchApp } from '../_shared/twitch.ts';

// Chat messages go through the chat filter Worker (workers/chat-filter, 19 Dec 2026): it forwards to
// twitch-eventsub only the messages that can matter, so chat doesn't use up the Edge Function quota.
const CHAT_FILTER = 'https://icemaraton-chat.icemaraton.workers.dev';
const callbackFor = (type: string, eventsub: string) => (type === 'channel.chat.message' ? CHAT_FILTER : eventsub);

// [type, version, needs user_id in the condition (chat is read as Iceman himself)]
const EVENTS: [type: string, version: string, asUser?: boolean][] = [
  ['channel.subscribe', '1'],
  ['channel.subscription.end', '1'],
  ['channel.subscription.message', '1'],
  ['channel.chat.message', '1', true],
  ['channel.subscription.gift', '1'],
  ['channel.cheer', '1'],
  ['stream.online', '1'],
  ['stream.offline', '1'],
  ['channel.update', '2'],
  ['channel.channel_points_custom_reward_redemption.add', '1'],
];

Deno.serve(async (req) => {
  const url = new URL(req.url);
  const db = admin();
  let cfg;
  let app;
  try {
    cfg = await getConfig(db);
    app = twitchApp();
  } catch {
    return page('Lipsește configurarea', '<p>Cheile aplicației Twitch nu sunt încă salvate în Supabase (Edge Functions → Secrets: TWITCH_CLIENT_ID și TWITCH_CLIENT_SECRET).</p>', false, 500);
  }
  const redirectUri = `${cfg.functions_url}/twitch-auth`;

  // POST with the cron secret: move only the chat subscription to its callback (the chat filter), without the
  // streamer reconnecting. First call: creates the new one. Next call, once Twitch shows it enabled: removes the
  // old ones (no gap; a chat message seen twice meanwhile is harmless: chat_sub_months and record_event never
  // count it twice). Answers with every chat subscription it found.
  if (req.method === 'POST') {
    if (!cfg.cron_secret || !safeEqual(req.headers.get('x-cron-secret') ?? '', cfg.cron_secret)) return json({ error: 'forbidden' }, 403);
    const eventsub = `${cfg.functions_url}/twitch-eventsub`;
    const target = callbackFor('channel.chat.message', eventsub);
    try {
      const t = await broadcasterToken(db, cfg);
      const at = await appToken();
      const chat: { id: string; status: string; callback: string }[] = [];
      let cursor = '';
      do {
        const r = await helix(`/eventsub/subscriptions?type=channel.chat.message${cursor ? `&after=${cursor}` : ''}`, at);
        const j = await r.json();
        for (const s of j.data ?? []) chat.push({ id: s.id, status: s.status, callback: s.transport?.callback ?? '' });
        cursor = j.pagination?.cursor ?? '';
      } while (cursor);
      let created: unknown = null;
      if (!chat.some((s) => s.callback === target && s.status === 'enabled')) {
        const create = () => helix('/eventsub/subscriptions', at, {
          method: 'POST',
          body: JSON.stringify({
            type: 'channel.chat.message', version: '1',
            condition: { broadcaster_user_id: t.user_id, user_id: t.user_id },
            transport: { method: 'webhook', callback: target, secret: cfg.eventsub_secret },
          }),
        });
        let r = await create();
        if (r.status === 409) {
          // Twitch allows one subscription per type and condition: remove ours, then create (a gap of a second).
          for (const s of chat) if (s.callback === eventsub || s.callback === target) {
            await helix(`/eventsub/subscriptions?id=${s.id}`, at, { method: 'DELETE' });
          }
          r = await create();
        }
        const j = await r.json().catch(() => ({}));
        if (!r.ok) return json({ error: `create_${r.status}`, detail: j?.message ?? null, before: chat }, 502);
        created = { id: j?.data?.[0]?.id, status: j?.data?.[0]?.status };
      }
      // Remove the old ones only once Twitch has confirmed the new one (a second call, seconds later).
      const removed: string[] = [];
      if (chat.some((s) => s.callback === target && s.status === 'enabled')) for (const s of chat) {
        if (s.callback === target && s.status === 'enabled') continue;
        if (s.callback !== eventsub && s.callback !== target) continue;   // never touch anything that isn't ours
        await helix(`/eventsub/subscriptions?id=${s.id}`, at, { method: 'DELETE' });
        removed.push(`${s.callback} (${s.status})`);
      }
      return json({ ok: true, target, before: chat, created, removed });
    } catch (err) {
      return json({ error: String(err) }, 500);
    }
  }

  // Step 1: send the streamer to Twitch.
  if (!url.searchParams.has('code') && !url.searchParams.has('error')) {
    const issued = String(Date.now());
    const state = `${issued}.${await hmacHex(cfg.eventsub_secret, 'state:' + issued)}`;
    const auth = new URL('https://id.twitch.tv/oauth2/authorize');
    auth.search = new URLSearchParams({
      response_type: 'code', client_id: app.id, redirect_uri: redirectUri,
      scope: SCOPES.join(' '), state, force_verify: 'true',
    }).toString();
    return Response.redirect(auth.toString(), 302);
  }

  if (url.searchParams.has('error')) {
    return page('Anulat', '<p>Twitch nu a dat acces. Poți încerca din nou oricând.</p>', false, 400);
  }

  // Step 2: back from Twitch.
  const [issued, mac] = (url.searchParams.get('state') ?? '').split('.');
  const fresh = Date.now() - Number(issued) < 15 * 60_000;
  if (!fresh || !mac || !safeEqual(mac, await hmacHex(cfg.eventsub_secret, 'state:' + issued))) {
    return page('Link expirat', '<p>Pornește conectarea din nou de pe pagina de moderatori.</p>', false, 400);
  }

  let token;
  try {
    token = await exchangeCode(url.searchParams.get('code')!, redirectUri);
  } catch (err) {
    console.error(err);
    return page('Nu a mers', '<p>Twitch a refuzat codul. Încearcă din nou.</p>', false, 400);
  }
  if (token.login.toLowerCase() !== cfg.broadcaster_login.toLowerCase()) {
    return page('Cont greșit', `<p>Trebuie conectat contul <strong>${cfg.broadcaster_login}</strong>, nu ${token.login}.</p>`, false, 403);
  }
  const missing = SCOPES.filter((s) => !token.scopes.includes(s));
  if (missing.length) {
    return page('Lipsesc permisiuni', `<p>Twitch nu a dat: ${missing.join(', ')}. Încearcă din nou și aprobă tot.</p>`, false, 400);
  }

  const { error } = await db.rpc('save_broadcaster_token', { p_token: token });
  if (error) {
    console.error(error);
    return page('Nu a mers', '<p>Nu am putut salva conexiunea.</p>', false, 500);
  }

  // (Re)create the EventSub webhooks, removing old ones that point here.
  const callback = `${cfg.functions_url}/twitch-eventsub`;
  const results: string[] = [];
  try {
    const at = await appToken();
    let cursor = '';
    do {
      const r = await helix(`/eventsub/subscriptions${cursor ? `?after=${cursor}` : ''}`, at);
      const j = await r.json();
      for (const s of j.data ?? []) {
        if (s.transport?.callback === callback || s.transport?.callback === CHAT_FILTER) await helix(`/eventsub/subscriptions?id=${s.id}`, at, { method: 'DELETE' });
      }
      cursor = j.pagination?.cursor ?? '';
    } while (cursor);

    for (const [type, version, asUser] of EVENTS) {
      const r = await helix('/eventsub/subscriptions', at, {
        method: 'POST',
        body: JSON.stringify({
          type, version,
          condition: asUser ? { broadcaster_user_id: token.user_id, user_id: token.user_id } : { broadcaster_user_id: token.user_id },
          transport: { method: 'webhook', callback: callbackFor(type, callback), secret: cfg.eventsub_secret },
        }),
      });
      results.push(`${type}: ${r.ok ? 'activ' : `eroare ${r.status}`}`);
      if (!r.ok) console.error(type, await r.text());
    }
  } catch (err) {
    console.error(err);
    return page('Aproape gata', '<p>Contul e conectat, dar abonarea la evenimente a eșuat. Mai apasă o dată butonul de conectare.</p>', false, 500);
  }

  const allOk = results.every((r) => r.endsWith('activ'));
  return page(
    allOk ? 'Gata!' : 'Aproape gata',
    `<p>Contul <strong>${token.login}</strong> e conectat. Subs, gift-urile, biții și statusul live ajung acum pe site.</p>
<p style="font-size:14px;color:#8C97A8">${results.join('<br>')}</p>`,
    allOk,
  );
});
