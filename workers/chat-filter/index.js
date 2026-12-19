// ICEMARATON chat filter (19 Dec 2026). Twitch sends every chat message as a webhook; each one used to be a
// Supabase Edge Function call (2 million a month on Pro). The Edge Function only ever looks at messages with a
// subscriber badge, and only once per chatter per badge month (chat_sub_months: resubs nobody shared). So:
//   * a chat message without a subscriber badge → answered here, never forwarded (the Edge Function ignored it too);
//   * a subscriber badge already settled in this Worker (same chatter, same months) → answered here;
//   * anything else (new badge months, verification challenges, revocations, any other event) → forwarded unchanged,
//     body and Twitch-Eventsub-* headers as received, so the Edge Function still checks Twitch's signature and decides.
// A badge is remembered only after the Edge Function answers X-Chat-Settled: 1 (signature valid, database answered),
// so a failed attempt is tried again with the next message, as before. Top viewers and streaks don't use chat
// messages (they come from the chatters list, watch-time), so nothing else depends on this path.
// Needs no secret: it verifies nothing itself and keeps nothing but «chatter id:months» keys in memory.

const TARGET = 'https://yvbxtsuddjqqoogdoqrx.supabase.co/functions/v1/twitch-eventsub';
const TTL_MS = 12 * 60 * 60 * 1000;
const MAX_KEYS = 50_000;
const settled = new Map(); // "chatterId:months" → expiry (ms)

/** Same as supabase/functions/_shared/badges.ts subBadge(): months from the subscriber/founder badge. */
function subMonths(badges) {
  const b = (Array.isArray(badges) ? badges : []).find((x) => x && (x.set_id === 'subscriber' || x.set_id === 'founder'));
  const months = Number.parseInt(b?.info ?? '', 10);
  return b && Number.isFinite(months) && months >= 1 ? months : null;
}

function isSettled(key) {
  const until = settled.get(key);
  if (until === undefined) return false;
  if (until > Date.now()) return true;
  settled.delete(key);
  return false;
}

export default {
  async fetch(req) {
    if (req.method !== 'POST') return new Response('ICEMARATON chat filter', { status: 200 });
    const body = await req.text();

    let key = null;
    if (req.headers.get('Twitch-Eventsub-Message-Type') === 'notification') {
      let msg = null;
      try { msg = JSON.parse(body); } catch { /* forward as is: the Edge Function answers */ }
      if (msg?.subscription?.type === 'channel.chat.message') {
        const e = msg.event ?? {};
        const months = subMonths(e.badges);
        if (!e.chatter_user_id || months === null) return new Response(null, { status: 204 });
        key = `${e.chatter_user_id}:${months}`;
        if (isSettled(key)) return new Response(null, { status: 204 });
      }
    }

    const headers = new Headers({ 'Content-Type': req.headers.get('Content-Type') ?? 'application/json' });
    for (const [k, v] of req.headers) if (k.toLowerCase().startsWith('twitch-eventsub-')) headers.set(k, v);
    let res;
    try {
      res = await fetch(TARGET, { method: 'POST', headers, body });
    } catch {
      return new Response('upstream unreachable', { status: 502 });   // Twitch retries
    }
    if (key && res.ok && res.headers.get('X-Chat-Settled') === '1') {
      if (settled.size >= MAX_KEYS) settled.clear();
      settled.set(key, Date.now() + TTL_MS);
    }
    const out = new Headers();
    const ct = res.headers.get('Content-Type');
    if (ct) out.set('Content-Type', ct);
    return new Response(res.status === 204 ? null : await res.text(), { status: res.status, headers: out });
  },
};
