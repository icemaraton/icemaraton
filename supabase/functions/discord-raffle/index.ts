// Discord raffles (migrations 20261224100000, 20261225100000, 20261226100000). Every 10 s (pg_cron → pg_net), while a Discord raffle is
// open or the bot has something to send:
//   1. reads the new posts in each open raffle's channel and sends them to discord_raffle_posts()
//      (one image + some text = valid; one message per person: the database has anything else deleted);
//   2. copies each valid post's image to Storage (bucket raffle-discord), since Discord's links expire;
//   3. removes everyone else's reactions in the channel's last 100 messages (owner, 11 Dec 2026: only the
//      bot reacts there; members are denied Add Reactions on the channel, but Discord still lets them
//      click a reaction that's already on a message);
//   4. watches the posts that are waiting or approved (the last 100 messages every run, the whole channel
//      every 2 minutes) and tells discord_raffle_sync() which were edited or deleted;
//   5. does what the outbox says: reactions (👀 ✅ ❌), messages (entries closed, the winner), deleting
//      messages that aren't allowed, editing its own (the rules).
// The bot token is the Edge Function secret DISCORD_BOT_TOKEN. In the Discord Developer Portal the bot
// needs «Message Content Intent» on; in the channel: View Channel, Read Message History, Add Reactions,
// Send Messages, Manage Messages (to remove reactions and messages). During «Mod test» the database gives it nothing to do.
// Deployed with verify_jwt = false; the cron call is checked with x-cron-secret.

import { admin, json, safeEqual } from '../_shared/twitch.ts';

const API = 'https://discord.com/api/v10';
const MAX_IMAGE = 8 * 1024 * 1024;
const MAX_SIDE = 900;          // the copy is resized by Discord's media proxy, enough for /mod
const PAGES = 5;               // up to 500 new posts per channel per run
const SWEEP_MAX = 25;          // reactions removed per channel per run (the rest next run)
const SCAN_PAGES = 50;         // the full scan reads at most 5,000 messages

interface Attachment { id: string; url: string; proxy_url?: string; content_type?: string; width?: number; height?: number; size?: number; filename?: string }
interface Reaction { count: number; me: boolean; me_burst?: boolean; count_details?: { burst?: number; normal?: number }; emoji: { id: string | null; name: string | null } }
interface Message {
  id: string; type: number; content: string; timestamp: string; edited_timestamp?: string | null;
  author: { id: string; username: string; global_name?: string | null; bot?: boolean };
  attachments: Attachment[];
  reactions?: Reaction[];
}
interface Plan {
  test: boolean; cron_secret: string;
  raffles: { id: number; channel: string; guild: string | null; cursor: string; scan: boolean; live: string[] }[];
  outbox: { id: number; channel: string; kind: 'react' | 'unreact' | 'say' | 'delete' | 'edit'; message: string | null; emoji: string | null; content: string | null; mention: string | null }[];
}

class DiscordError extends Error {
  constructor(public code: string, public retryAfter = 0) { super(code); }
}

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

Deno.serve(async (req) => {
  const db = admin();
  const { data, error } = await db.rpc('discord_raffle_plan');
  if (error) return json({ error: error.message }, 500);
  const plan = data as Plan;
  if (!safeEqual(req.headers.get('x-cron-secret') ?? '', plan.cron_secret ?? '')) return json({ error: 'forbidden' }, 403);
  if (plan.test) return json({ skipped: 'test' });

  const token = Deno.env.get('DISCORD_BOT_TOKEN');
  const call = async (method: string, path: string, body?: unknown) => {
    const res = await fetch(API + path, {
      method,
      headers: { Authorization: `Bot ${token}`, ...(body ? { 'Content-Type': 'application/json' } : {}), 'User-Agent': 'DiscordBot (https://icemanlucky.ro, 1)' },
      body: body ? JSON.stringify(body) : undefined,
    });
    if (res.status === 429) {
      const j = await res.json().catch(() => ({}));
      throw new DiscordError('rate_limited', Math.ceil((Number(j?.retry_after) || 1) * 1000));
    }
    if (res.status === 401) throw new DiscordError('bad_token');
    if (res.status === 403) throw new DiscordError('no_access');
    if (res.status === 404) throw new DiscordError('not_found');
    if (!res.ok) throw new DiscordError(`http_${res.status}`);
    return res.status === 204 ? null : res.json();
  };

  // Without a token, or without the Message Content intent (posts would read as empty), read nothing.
  let readError: string | null = null, botId = '';
  if (!token) readError = 'no_token';
  else if (plan.raffles.length) {
    try {
      const app = await call('GET', '/applications/@me');
      botId = String(app?.bot?.id ?? app?.id ?? '');
      const flags = Number(app?.flags) || 0;
      if (!(flags & (1 << 18)) && !(flags & (1 << 19))) readError = 'no_intent';
    } catch (e) { readError = e instanceof DiscordError ? e.code : 'network'; }
  }

  const report: Record<string, unknown> = {};
  for (const r of plan.raffles) {
    if (readError) { await db.rpc('discord_raffle_posts', { p_raffle: r.id, p_cursor: r.cursor, p_posts: [], p_error: readError }); continue; }
    let cursor = r.cursor, guild = r.guild, err: string | null = null;
    const posts: unknown[] = [];
    try {
      if (!guild) guild = (await call('GET', `/channels/${r.channel}`))?.guild_id ?? null;
      for (let page = 0; page < PAGES; page++) {
        const list = (await call('GET', `/channels/${r.channel}/messages?after=${cursor}&limit=100`)) as Message[];
        if (!list.length) break;
        list.sort((a, b) => (BigInt(a.id) < BigInt(b.id) ? -1 : 1));
        for (const m of list) {
          cursor = m.id;
          if (m.author?.bot || (m.type !== 0 && m.type !== 19)) continue;   // plain posts and replies only
          posts.push(await toPost(db, r.id, m));
        }
        if (list.length < 100) break;
      }
    } catch (e) {
      err = e instanceof DiscordError ? e.code : 'network';
      if (err === 'rate_limited') err = null;   // try again next run, from where it stopped
    }
    // The latest 100 messages: for the reaction sweep and the watched posts.
    let recent: Message[] | null = null, swept = 0;
    if (!err && botId) {
      try { recent = (await call('GET', `/channels/${r.channel}/messages?limit=100`)) as Message[]; } catch { /* next run */ }
      if (recent) {
        try { swept = await sweep(call, r.channel, botId, recent); }
        catch (e) {
          const code = e instanceof DiscordError ? e.code : 'network';
          if (code === 'no_access') err = 'no_manage';   // reads work, so it's the missing Manage Messages
          else if (code !== 'rate_limited' && code !== 'not_found') err = code;
        }
      }
    }
    const { data: res } = await db.rpc('discord_raffle_posts', { p_raffle: r.id, p_cursor: cursor, p_posts: posts, p_error: err, p_guild: guild });
    let sync: unknown = null;
    if (recent) {
      // The whole channel when it's due (or when it's under 100 messages anyway); else only the recent ones.
      let seen = recent, full = recent.length < 100;
      if (r.scan && !full) {
        const all = await scanAll(call, r.channel).catch(() => null);
        if (all) { seen = all; full = true; }
      }
      const changes = watched(r.live ?? [], seen, full);
      if (changes.length || full) sync = (await db.rpc('discord_raffle_sync', { p_raffle: r.id, p_changes: changes, p_full: full })).data;
    }
    report[r.id] = { read: posts.length, swept, ...(res ?? {}), sync, error: err };
  }

  // The outbox, in order; stop at a rate limit (the rest waits for the next run).
  const done: { id: number; error?: string }[] = [];
  let limited = false;
  for (const o of plan.outbox) {
    if (limited || !token) { done.push({ id: o.id, error: token ? 'rate_limited' : 'no_token' }); continue; }
    try {
      if (o.kind === 'say') {
        await call('POST', `/channels/${o.channel}/messages`, {
          content: o.content, allowed_mentions: { parse: [], users: o.mention ? [o.mention] : [] },
        });
      } else if (o.kind === 'edit') {
        await call('PATCH', `/channels/${o.channel}/messages/${o.message}`, { content: o.content, allowed_mentions: { parse: [] } });
      } else if (o.kind === 'delete') {
        await call('DELETE', `/channels/${o.channel}/messages/${o.message}`);   // already gone: not_found, done below
        await sleep(300);
      } else {
        const path = `/channels/${o.channel}/messages/${o.message}/reactions/${encodeURIComponent(o.emoji ?? '')}/@me`;
        try { await call(o.kind === 'react' ? 'PUT' : 'DELETE', path); }
        catch (e) { if (!(e instanceof DiscordError && e.code === 'not_found' && o.kind === 'unreact')) throw e; }
        await sleep(300);   // reactions: about 4 a second per channel
      }
      done.push({ id: o.id });
    } catch (e) {
      const code = e instanceof DiscordError ? e.code : 'network';
      // A deleted message can't get a reaction or be deleted again: nothing to retry.
      if (code === 'not_found') done.push({ id: o.id });
      else { done.push({ id: o.id, error: code }); if (code === 'rate_limited') limited = true; }
    }
  }
  if (done.length) await db.rpc('discord_outbox_done', { p: done });
  return json({ raffles: report, outbox: done.length, readError });
});

type Call = (method: string, path: string, body?: unknown) => Promise<any>;

/** Every message in the channel, newest first (null if it has more than SCAN_PAGES pages). */
async function scanAll(call: Call, channel: string): Promise<Message[] | null> {
  const all: Message[] = [];
  let before = '';
  for (let page = 0; page < SCAN_PAGES; page++) {
    const list = (await call('GET', `/channels/${channel}/messages?limit=100${before ? `&before=${before}` : ''}`)) as Message[];
    all.push(...list);
    if (list.length < 100) return all;
    before = list.reduce((min, m) => (BigInt(m.id) < BigInt(min) ? m.id : min), list[0].id);
  }
  return null;
}

/** What happened to the watched posts: edited ones (the database compares the edit time) and deleted ones.
 *  A post is known deleted only if the messages read cover it: the whole channel, or anything newer than
 *  the oldest of the recent messages. */
function watched(live: string[], seen: Message[], full: boolean) {
  const byId = new Map(seen.map((m) => [m.id, m]));
  const floor = seen.length ? seen.reduce((min, m) => (BigInt(m.id) < min ? BigInt(m.id) : min), BigInt(seen[0].id)) : null;
  const changes: Record<string, unknown>[] = [];
  for (const id of live) {
    const m = byId.get(id);
    if (m) {
      if (m.edited_timestamp) changes.push({ id, kind: 'edited', edited: m.edited_timestamp, valid: isValid(m), body: (m.content ?? '').trim().slice(0, 1000) });
    } else if (full || (floor !== null && BigInt(id) > floor)) {
      changes.push({ id, kind: 'deleted' });
    }
  }
  return changes;
}

const IMAGE_TYPES = ['image/png', 'image/jpeg', 'image/gif', 'image/webp'];
/** One image and some text, nothing else. */
function imagesOf(m: Message) {
  // PNG, JPEG, GIF and WebP only: an SVG can carry script (security review, 19 Dec 2026).
  return (m.attachments ?? []).filter((a) => IMAGE_TYPES.includes((a.content_type ?? '').split(';')[0].trim().toLowerCase())
    || (!a.content_type && /\.(png|jpe?g|webp|gif)$/i.test(a.filename ?? '')));
}
function isValid(m: Message) {
  return (m.content ?? '').trim().length > 0 && imagesOf(m).length === 1 && (m.attachments ?? []).length === 1;
}

/** Removes every reaction in the channel's last 100 messages that isn't the bot's own. */
async function sweep(call: Call, channel: string, botId: string, list: Message[]): Promise<number> {
  let removed = 0;
  for (const m of list) {
    for (const re of m.reactions ?? []) {
      const burst = re.count_details?.burst ?? 0, normal = re.count_details?.normal ?? re.count - burst;
      const others = [normal - (re.me ? 1 : 0), burst - (re.me_burst ? 1 : 0)];
      const emoji = encodeURIComponent(re.emoji.id ? `${re.emoji.name ?? '_'}:${re.emoji.id}` : re.emoji.name ?? '');
      for (const type of [0, 1]) {
        if (others[type] <= 0) continue;
        const users = (await call('GET', `/channels/${channel}/messages/${m.id}/reactions/${emoji}?type=${type}&limit=100`)) as { id: string }[];
        for (const u of users) {
          if (u.id === botId) continue;
          if (removed >= SWEEP_MAX) return removed;
          try { await call('DELETE', `/channels/${channel}/messages/${m.id}/reactions/${emoji}/${u.id}`); }
          catch (e) { if (!(e instanceof DiscordError && e.code === 'not_found')) throw e; }
          removed++;
          await sleep(300);
        }
      }
    }
  }
  return removed;
}

/** One message → the post the database expects; a valid one gets its image copied to Storage. */
async function toPost(db: ReturnType<typeof admin>, raffle: number, m: Message) {
  const text = (m.content ?? '').trim();
  const valid = isValid(m);
  let image: string | null = null;
  if (valid) image = await copyImage(db, raffle, m.id, imagesOf(m)[0]).catch(() => null);
  return {
    id: m.id, author_id: m.author.id, login: m.author.username, name: m.author.global_name || m.author.username,
    body: text.slice(0, 1000), image, at: m.timestamp, valid, edited: m.edited_timestamp ?? null,
  };
}

async function copyImage(db: ReturnType<typeof admin>, raffle: number, messageId: string, a: Attachment): Promise<string | null> {
  // A smaller copy through Discord's media proxy (webp); the original if that fails.
  const w = a.width ?? 0, h = a.height ?? 0;
  const k = w && h ? Math.min(1, MAX_SIDE / Math.max(w, h)) : 1;
  const sized = a.proxy_url && w && h
    ? `${a.proxy_url}${a.proxy_url.includes('?') ? '&' : '?'}format=webp&width=${Math.round(w * k)}&height=${Math.round(h * k)}`
    : null;
  let res: Response | null = null;
  for (const url of [sized, a.url].filter(Boolean) as string[]) {
    const r = await fetch(url).catch(() => null);
    if (r?.ok && IMAGE_TYPES.includes((r.headers.get('content-type') ?? '').split(';')[0].trim().toLowerCase())) { res = r; break; }
  }
  if (!res) return null;
  const type = (res.headers.get('content-type') ?? 'image/webp').split(';')[0];
  const bytes = new Uint8Array(await res.arrayBuffer());
  if (bytes.byteLength > MAX_IMAGE) return null;
  const ext = type === 'image/png' ? 'png' : type === 'image/jpeg' ? 'jpg' : type === 'image/gif' ? 'gif' : 'webp';
  const path = `${raffle}/${messageId}.${ext}`;
  const { error } = await db.storage.from('raffle-discord').upload(path, bytes, { contentType: type, upsert: true });
  if (error) return null;
  return db.storage.from('raffle-discord').getPublicUrl(path).data.publicUrl;
}
