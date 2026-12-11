-- Raffles from a Discord channel (owner, 11 Dec 2026): «players send one image and some text in a special
-- channel… they enter a raffle… open until the streamer chooses to close them».
--   * A raffle's rule can be 'discord' with the channel's id. The Edge Function discord-raffle reads the
--     channel every 15 s while the raffle is open (bot token: secret DISCORD_BOT_TOKEN) and sends each new
--     post here (discord_raffle_posts).
--   * A post needs exactly one image and some text. The first one per person waits on /mod (👀); a
--     moderator approves it (✅, the person is on the list) or rejects it (❌, they may post again).
--     Later posts from the same person and posts without image or text get ❌ and never count.
--   * Entries close with «Închide înscrierile» (or the first «Trage la sorți»); posts after that are not
--     read. The bot says in the channel when entries close or reopen and who won (it tags the winner).
--   * On stream (owner: «only one winner and only one raffle to animate… no set date»): entries stay open
--     the whole marathon, so the raffle is not on stream while they are open. «Trage la sorți» puts it on
--     stream by itself and plays it like every raffle (3·2·1, the reel, the winner's name). One winner.
--   * Free to enter, like every raffle (gambling rules).
--   * During «Mod test» nothing is read from or sent to Discord; the SIMULARE box adds test posts.

alter table public.raffles drop constraint if exists raffles_rule_check;
alter table public.raffles add constraint raffles_rule_check check (rule in ('all', 'subs', 'hours', 'points', 'discord'));
alter table public.raffles add column if not exists discord_channel text check (discord_channel is null or discord_channel ~ '^[0-9]{15,22}$');
alter table public.raffles add constraint raffles_discord_channel check (rule <> 'discord' or discord_channel is not null);

-- The bot's reading state per raffle, apart from public.raffles so its runs every 15 s don't touch
-- the raffle (and the OBS piece) each time.
create table private.raffle_discord_state (
  raffle_id   bigint primary key references public.raffles (id) on delete cascade,
  channel     text not null,
  guild       text,
  cursor      text not null,            -- the last message id read
  error       text,
  read_at     timestamptz,
  claim_at    timestamptz
);

create table public.raffle_discord_posts (
  message_id    text primary key,
  raffle_id     bigint not null references public.raffles (id) on delete cascade,
  author_id     text not null,
  author_login  text,
  author_name   text,
  body          text check (body is null or length(body) <= 1000),
  image_url     text check (image_url is null or image_url ~ '^https://'),
  posted_at     timestamptz not null,
  status        text not null check (status in ('pending', 'approved', 'rejected', 'duplicate', 'invalid')),
  decided_by    text,
  decided_at    timestamptz,
  created_at    timestamptz not null default now()
);
create index raffle_discord_posts_raffle on public.raffle_discord_posts (raffle_id, status);
-- One live post per person and raffle (a rejected one frees the place).
create unique index raffle_discord_one_live on public.raffle_discord_posts (raffle_id, author_id) where status in ('pending', 'approved');
alter table public.raffle_discord_posts enable row level security;
revoke all on public.raffle_discord_posts from anon, authenticated;
grant all on public.raffle_discord_posts to service_role;

-- What the bot still has to do on Discord: reactions and messages (claimed for 60 s by a run).
create table private.discord_outbox (
  id          bigserial primary key,
  channel_id  text not null,
  kind        text not null check (kind in ('react', 'unreact', 'say')),
  message_id  text,
  emoji       text,
  content     text,
  mention     text,
  created_at  timestamptz not null default now(),
  claimed_at  timestamptz,
  done_at     timestamptz,
  tries       integer not null default 0,
  error       text
);
create index discord_outbox_todo on private.discord_outbox (id) where done_at is null;

-- Images copied from Discord (its links expire): public, written only by the Edge Function.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('raffle-discord', 'raffle-discord', true, 8388608, array['image/png', 'image/jpeg', 'image/webp', 'image/gif'])
  on conflict (id) do nothing;

-- A Discord message id for a moment (only later messages are read).
create or replace function private.discord_snowflake(p_at timestamptz)
returns text language sql immutable set search_path = '' as $$
  select (((extract(epoch from p_at) * 1000)::bigint - 1420070400000) << 22)::text;
$$;

create or replace function private.discord_send(p_channel text, p_kind text, p_message text, p_emoji text, p_content text default null, p_mention text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_channel is null or private.test_active() or left(coalesce(p_message, ''), 5) = 'test-' then return; end if;
  insert into private.discord_outbox (channel_id, kind, message_id, emoji, content, mention)
    values (p_channel, p_kind, p_message, p_emoji, p_content, p_mention);
end; $$;

create or replace function private.raffle_rule_ok(p_rule text, p_min_hours numeric)
returns void language plpgsql immutable set search_path = '' as $$
begin
  if p_rule not in ('all', 'subs', 'hours', 'points', 'discord') then raise exception 'bad_raffle' using errcode = 'P0001'; end if;
  if p_rule = 'hours' and (p_min_hours is null or p_min_hours <= 0 or p_min_hours > 2000) then
    raise exception 'bad_raffle_hours' using errcode = 'P0001';
  end if;
end; $$;

-- The list: for 'points' and 'discord' the people who entered (approved posts for Discord).
create or replace function private.raffle_eligible(p_raffle bigint, p_rule text, p_min_hours numeric, p_mods boolean, p_past boolean, p_repeat boolean)
returns table (twitch_id text, login text, shown text, can_win boolean) language sql stable security definer set search_path = '' as $$
  with b as (select lower(btrim(s.broadcaster_login)) as l from private.settings s where s.id = 1),
  base as (
    select p.twitch_id, p.login, p.shown from private.raffle_pool(p_rule, p_min_hours, p_mods) p where p_rule not in ('points', 'discord')
    union all
    select e.twitch_id, coalesce(e.display_name, e.login), public.public_name(e.login, e.display_name)
      from public.raffle_entries e
      where p_rule in ('points', 'discord') and e.raffle_id = p_raffle
        and lower(coalesce(e.login, '')) is distinct from (select l from b)
        and (p_mods or not exists (select 1 from public.viewers v where v.is_moderator and (v.twitch_id = e.twitch_id or lower(v.login) = lower(e.login))))
  )
  select p.twitch_id, p.login, p.shown,
         (p_repeat or not exists (select 1 from public.raffle_draws d where d.raffle_id = p_raffle
                                  and (d.twitch_id = p.twitch_id or (d.twitch_id is null and d.login = p.login))))
     and (p_past or not exists (select 1 from public.raffle_draws d where d.raffle_id is distinct from p_raffle
                                and (d.twitch_id = p.twitch_id or (d.twitch_id is null and d.login = p.login))))
    from base p;
$$;
revoke execute on function private.raffle_eligible(bigint, text, numeric, boolean, boolean, boolean) from public, anon, authenticated;

create or replace function public.mod_raffle_count(p_rule text, p_min_hours numeric default null, p_include_mods boolean default false, p_allow_past boolean default true)
returns integer language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_moderator();
  perform private.raffle_rule_ok(p_rule, p_min_hours);
  if p_rule in ('points', 'discord') then return 0; end if;   -- the list fills as people enter
  return (select count(*) from private.raffle_eligible(null, p_rule, p_min_hours, coalesce(p_include_mods, false), coalesce(p_allow_past, true), false) e where e.can_win);
end; $$;

-- Save, plus the Discord channel. The channel locks once a post came in; leaving 'discord' too.
drop function if exists public.mod_raffle_save(bigint, text, text, text, numeric, boolean, boolean, boolean, integer);
create or replace function public.mod_raffle_save(p_id bigint, p_prize text, p_sponsor text, p_rule text, p_min_hours numeric default null,
  p_include_mods boolean default false, p_allow_past boolean default true, p_allow_repeat boolean default false, p_points_cost integer default null,
  p_discord_channel text default null)
returns bigint language plpgsql security definer set search_path = '' as $$
declare
  r public.raffles%rowtype;
  hrs numeric := case when p_rule = 'hours' then p_min_hours end;
  cost integer := case when p_rule = 'points' then p_points_cost end;
  chan text := case when p_rule = 'discord' then nullif(btrim(coalesce(p_discord_channel, '')), '') end;
  has_posts boolean;
  new_id bigint;
begin
  perform private.require_moderator();
  if length(btrim(coalesce(p_prize, ''))) not between 1 and 120 then raise exception 'bad_raffle_prize' using errcode = 'P0001'; end if;
  perform private.raffle_rule_ok(p_rule, hrs);
  if p_rule = 'points' and (cost is null or cost not between 1 and 1000000) then raise exception 'bad_raffle_points' using errcode = 'P0001'; end if;
  if p_rule = 'discord' and (chan is null or chan !~ '^[0-9]{15,22}$') then raise exception 'bad_discord_channel' using errcode = 'P0001'; end if;
  if chan is not null and exists (select 1 from public.raffles x where x.rule = 'discord' and x.discord_channel = chan and x.ended_at is null
                                    and x.id is distinct from p_id) then
    raise exception 'discord_channel_busy' using errcode = 'P0001';
  end if;
  if p_id is null then
    insert into public.raffles (prize, sponsor, rule, min_hours, points_cost, include_mods, allow_past_winners, allow_repeat, created_by, on_stream, discord_channel)
      values (btrim(p_prize), nullif(btrim(coalesce(p_sponsor, '')), ''), p_rule, hrs, cost,
              coalesce(p_include_mods, false), coalesce(p_allow_past, true), coalesce(p_allow_repeat, false), private.me_login(),
              not exists (select 1 from public.raffles x where x.on_stream), chan)
      returning id into new_id;
    if chan is not null then
      insert into private.raffle_discord_state (raffle_id, channel, cursor) values (new_id, chan, private.discord_snowflake(now()));
    end if;
    return new_id;
  end if;
  select * into r from public.raffles where id = p_id for update;
  if not found then raise exception 'no_raffle' using errcode = 'P0001'; end if;
  if r.ended_at is not null then raise exception 'raffle_ended' using errcode = 'P0001'; end if;
  if (r.rule, r.min_hours, r.points_cost) is distinct from (p_rule, hrs, cost) and exists (select 1 from public.raffle_draws d where d.raffle_id = p_id) then
    raise exception 'raffle_drawn' using errcode = 'P0001';
  end if;
  if r.rule = 'points' and p_rule = 'points' and r.points_cost is distinct from cost
     and (r.twitch_reward_id is not null or exists (select 1 from public.raffle_entries e where e.raffle_id = p_id)) then
    raise exception 'raffle_cost_locked' using errcode = 'P0001';
  end if;
  if r.rule = 'points' and p_rule <> 'points' then
    if exists (select 1 from public.raffle_entries e where e.raffle_id = p_id) then raise exception 'raffle_has_entries' using errcode = 'P0001'; end if;
    if r.twitch_reward_id is not null then insert into private.raffle_reward_trash (reward_id) values (r.twitch_reward_id) on conflict do nothing; end if;
    update public.raffles set twitch_reward_id = null, reward_error = null, entries_closed_at = null where id = p_id;
  end if;
  has_posts := exists (select 1 from public.raffle_discord_posts p where p.raffle_id = p_id);
  if r.rule = 'discord' and (p_rule <> 'discord' or chan is distinct from r.discord_channel) and has_posts then
    raise exception using message = case when p_rule <> 'discord' then 'raffle_has_entries' else 'discord_channel_locked' end, errcode = 'P0001';
  end if;
  update public.raffles set prize = btrim(p_prize), sponsor = nullif(btrim(coalesce(p_sponsor, '')), ''), rule = p_rule, min_hours = hrs, points_cost = cost,
      include_mods = coalesce(p_include_mods, false), allow_past_winners = coalesce(p_allow_past, true), allow_repeat = coalesce(p_allow_repeat, false),
      discord_channel = chan
    where id = p_id;
  -- A new channel is read from now on.
  if chan is null then
    delete from private.raffle_discord_state where raffle_id = p_id;
  elsif chan is distinct from r.discord_channel then
    insert into private.raffle_discord_state (raffle_id, channel, cursor) values (p_id, chan, private.discord_snowflake(now()))
      on conflict (raffle_id) do update set channel = excluded.channel, cursor = excluded.cursor, guild = null, error = null, read_at = null, claim_at = null;
  end if;
  return p_id;
end; $$;
revoke all on function public.mod_raffle_save(bigint, text, text, text, numeric, boolean, boolean, boolean, integer, text) from public, anon;
grant execute on function public.mod_raffle_save(bigint, text, text, text, numeric, boolean, boolean, boolean, integer, text) to authenticated;

-- A moderator approves (on the list) or rejects a post. Changeable until the raffle ends; a winner stays.
create or replace function public.mod_discord_decide(p_message text, p_ok boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare
  p public.raffle_discord_posts%rowtype;
  r public.raffles%rowtype;
  tid text;
begin
  perform private.require_moderator();
  select * into p from public.raffle_discord_posts where message_id = p_message for update;
  if not found then raise exception 'discord_post_missing' using errcode = 'P0001'; end if;
  select * into r from public.raffles where id = p.raffle_id for update;
  if r.ended_at is not null then raise exception 'raffle_ended' using errcode = 'P0001'; end if;
  if p.status not in ('pending', 'approved', 'rejected') then raise exception 'discord_post_invalid' using errcode = 'P0001'; end if;
  tid := 'discord:' || p.author_id;
  if p_ok then
    if p.status = 'approved' then return; end if;
    if exists (select 1 from public.raffle_discord_posts x where x.raffle_id = p.raffle_id and x.author_id = p.author_id
                 and x.status in ('pending', 'approved') and x.message_id <> p.message_id) then
      raise exception 'discord_has_entry' using errcode = 'P0001';
    end if;
    update public.raffle_discord_posts set status = 'approved', decided_by = private.me_login(), decided_at = now() where message_id = p.message_id;
    insert into public.raffle_entries (raffle_id, twitch_id, login, display_name, redemption_id)
      values (p.raffle_id, tid, lower(p.author_login), p.author_name, p.message_id)
      on conflict (raffle_id, twitch_id) do nothing;
    perform private.discord_send(r.discord_channel, 'unreact', p.message_id, '👀');
    perform private.discord_send(r.discord_channel, 'unreact', p.message_id, '❌');
    perform private.discord_send(r.discord_channel, 'react', p.message_id, '✅');
  else
    if p.status = 'rejected' then return; end if;
    if exists (select 1 from public.raffle_draws d where d.raffle_id = p.raffle_id and d.twitch_id = tid) then
      raise exception 'discord_winner' using errcode = 'P0001';
    end if;
    update public.raffle_discord_posts set status = 'rejected', decided_by = private.me_login(), decided_at = now() where message_id = p.message_id;
    delete from public.raffle_entries where raffle_id = p.raffle_id and twitch_id = tid;
    perform private.discord_send(r.discord_channel, 'unreact', p.message_id, '👀');
    perform private.discord_send(r.discord_channel, 'unreact', p.message_id, '✅');
    perform private.discord_send(r.discord_channel, 'react', p.message_id, '❌');
  end if;
end; $$;
revoke all on function public.mod_discord_decide(text, boolean) from public, anon;
grant execute on function public.mod_discord_decide(text, boolean) to authenticated;

-- The bot speaks in the channel: entries closed / reopened, and each winner.
create or replace function private.on_raffle_discord_change()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.rule = 'discord' and new.discord_channel is not null and old.ended_at is null
     and (old.entries_closed_at is null) <> (new.entries_closed_at is null) then
    perform private.discord_send(new.discord_channel, 'say', null, null,
      format('Înscrierile la tombola **%s** s-au %s.', new.prize, case when new.entries_closed_at is null then 'redeschis' else 'închis' end));
  end if;
  return new;
end; $$;
create trigger raffle_discord_said after update on public.raffles for each row execute function private.on_raffle_discord_change();

create or replace function private.on_raffle_discord_draw()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  r public.raffles%rowtype;
  uid text := substring(new.twitch_id from '^discord:([0-9]+)$');
begin
  select * into r from public.raffles where id = new.raffle_id;
  if r.rule <> 'discord' then return new; end if;
  -- The draw is the raffle's moment on stream: it takes the OBS piece (entries are closed by now).
  update public.raffles set on_stream = false where on_stream and id <> new.raffle_id;
  update public.raffles set on_stream = true where id = new.raffle_id and not on_stream;
  if uid is null then return new; end if;
  perform private.discord_send(r.discord_channel, 'say', null, null,
    format('Câștigător la tombola **%s**: <@%s>!', r.prize, uid), uid);
  return new;
end; $$;
create trigger raffle_discord_winner after insert on public.raffle_draws for each row execute function private.on_raffle_discord_draw();

-- One winner per Discord raffle.
create or replace function private.raffle_discord_one_winner()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.raffles r where r.id = new.raffle_id and r.rule = 'discord')
     and exists (select 1 from public.raffle_draws d where d.raffle_id = new.raffle_id) then
    raise exception 'raffle_one_winner' using errcode = 'P0001';
  end if;
  return new;
end; $$;
create trigger raffle_discord_one_winner before insert on public.raffle_draws for each row execute function private.raffle_discord_one_winner();

-- Not on stream while entries are open: a new Discord raffle doesn't take the OBS piece, reopening entries
-- takes it off, and «Pune pe stream» is refused until entries close.
create or replace function private.raffle_discord_off_stream()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.rule = 'discord' and new.entries_closed_at is null and new.ended_at is null and new.on_stream then
    if tg_op = 'UPDATE' and not old.on_stream and old.rule = 'discord' and old.entries_closed_at is null then
      raise exception 'discord_entries_open' using errcode = 'P0001';
    end if;
    new.on_stream := false;
  end if;
  return new;
end; $$;
create trigger raffle_discord_off_stream before insert or update on public.raffles for each row execute function private.raffle_discord_off_stream();

-- The Edge Function asks what to read and what to send (service role). It claims each for 60 s,
-- so two runs at once don't read a channel twice or say something twice.
create or replace function public.discord_raffle_plan()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  rids bigint[];
  oids bigint[];
begin
  if private.test_active() then
    return jsonb_build_object('test', true, 'cron_secret', (select decrypted_secret from vault.decrypted_secrets where name = 'cron_secret'),
                              'raffles', '[]'::jsonb, 'outbox', '[]'::jsonb);
  end if;
  rids := array(select r.id from public.raffles r join private.raffle_discord_state st on st.raffle_id = r.id
                where r.rule = 'discord' and r.ended_at is null and r.entries_closed_at is null
                  and (st.claim_at is null or st.claim_at < now() - interval '60 seconds'));
  update private.raffle_discord_state set claim_at = now() where raffle_id = any (rids);
  oids := array(select id from private.discord_outbox
                where done_at is null and (claimed_at is null or claimed_at < now() - interval '60 seconds')
                order by id limit 40);
  update private.discord_outbox set claimed_at = now() where id = any (oids);
  return jsonb_build_object(
    'test', false,
    'cron_secret', (select decrypted_secret from vault.decrypted_secrets where name = 'cron_secret'),
    'raffles', coalesce((select jsonb_agg(jsonb_build_object('id', raffle_id, 'channel', channel, 'guild', guild, 'cursor', cursor) order by raffle_id)
               from private.raffle_discord_state where raffle_id = any (rids)), '[]'::jsonb),
    'outbox', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'channel', channel_id, 'kind', kind, 'message', message_id,
                 'emoji', emoji, 'content', content, 'mention', mention) order by id)
               from private.discord_outbox where id = any (oids)), '[]'::jsonb));
end; $$;

-- New posts from one channel. p_posts = [{id, author_id, login, name, body, image, at, valid}], oldest first.
create or replace function public.discord_raffle_posts(p_raffle bigint, p_cursor text, p_posts jsonb, p_error text default null, p_guild text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  r public.raffles%rowtype;
  x jsonb;
  st text;
  added integer := 0;
begin
  select * into r from public.raffles where id = p_raffle;
  if not found then return jsonb_build_object('added', 0); end if;
  -- The state row is the lock: one run at a time per raffle.
  update private.raffle_discord_state set read_at = now(), claim_at = null, error = p_error, guild = coalesce(p_guild, guild),
      cursor = case when p_cursor ~ '^[0-9]+$' and p_cursor::numeric > cursor::numeric then p_cursor else cursor end
    where raffle_id = p_raffle;
  -- Closed, ended or a test meanwhile: nothing more counts.
  if r.rule <> 'discord' or r.ended_at is not null or r.entries_closed_at is not null or private.test_active() then
    return jsonb_build_object('added', 0);
  end if;
  for x in select * from jsonb_array_elements(coalesce(p_posts, '[]'::jsonb)) loop
    continue when coalesce(x ->> 'id', '') !~ '^[0-9]+$' or coalesce(x ->> 'author_id', '') !~ '^[0-9]+$'
               or exists (select 1 from public.raffle_discord_posts p where p.message_id = x ->> 'id');
    st := case when not coalesce((x ->> 'valid')::boolean, false) then 'invalid'
               when exists (select 1 from public.raffle_discord_posts p where p.raffle_id = p_raffle and p.author_id = x ->> 'author_id'
                              and p.status in ('pending', 'approved')) then 'duplicate'
               else 'pending' end;
    insert into public.raffle_discord_posts (message_id, raffle_id, author_id, author_login, author_name, body, image_url, posted_at, status)
      values (x ->> 'id', p_raffle, x ->> 'author_id', left(x ->> 'login', 40), left(x ->> 'name', 60), left(x ->> 'body', 1000),
              case when x ->> 'image' ~ '^https://' then x ->> 'image' end, coalesce((x ->> 'at')::timestamptz, now()), st);
    perform private.discord_send(r.discord_channel, 'react', x ->> 'id', case when st = 'pending' then '👀' else '❌' end);
    added := added + 1;
  end loop;
  if added > 0 and exists (select 1 from public.raffle_discord_posts p where p.raffle_id = p_raffle and p.status = 'pending' and p.created_at > now() - interval '5 seconds') then
    perform private.alert('discord', format('Tombola «%s»: postări noi de aprobat pe /mod (PREMII → Tombole).', r.prize), interval '15 minutes');
  end if;
  return jsonb_build_object('added', added);
end; $$;

create or replace function public.discord_outbox_done(p jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  x jsonb;
begin
  for x in select * from jsonb_array_elements(coalesce(p, '[]'::jsonb)) loop
    if nullif(x ->> 'error', '') is null then
      update private.discord_outbox set done_at = now(), error = null where id = (x ->> 'id')::bigint;
    else
      -- Rate limited: try again on the next run, without counting it.
      update private.discord_outbox set claimed_at = null,
          tries = tries + case when x ->> 'error' = 'rate_limited' then 0 else 1 end, error = x ->> 'error',
          done_at = case when x ->> 'error' <> 'rate_limited' and tries + 1 >= 5 then now() end
        where id = (x ->> 'id')::bigint;
    end if;
  end loop;
  delete from private.discord_outbox where done_at < now() - interval '7 days';
end; $$;

revoke all on function public.discord_raffle_plan(), public.discord_raffle_posts(bigint, text, jsonb, text, text), public.discord_outbox_done(jsonb) from public, anon, authenticated;
grant execute on function public.discord_raffle_plan(), public.discord_raffle_posts(bigint, text, jsonb, text, text), public.discord_outbox_done(jsonb) to service_role;
revoke all on function private.discord_snowflake(timestamptz), private.discord_send(text, text, text, text, text, text),
  private.on_raffle_discord_change(), private.on_raffle_discord_draw(), private.raffle_discord_one_winner(),
  private.raffle_discord_off_stream() from public, anon, authenticated;

-- /mod: the Discord fields and the posts waiting for a decision (plus the decided ones, newest first).
create or replace function public.mod_raffles()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_moderator();
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', r.id, 'prize', r.prize, 'sponsor', r.sponsor, 'rule', r.rule, 'min_hours', r.min_hours,
      'include_mods', r.include_mods, 'allow_past_winners', r.allow_past_winners, 'allow_repeat', r.allow_repeat,
      'points_cost', r.points_cost, 'entries_closed_at', r.entries_closed_at,
      'on_twitch', r.twitch_reward_id is not null, 'reward_error', r.reward_error,
      'on_stream', r.on_stream, 'ended_at', r.ended_at,
      'entries', (select count(*) from public.raffle_entries e where e.raffle_id = r.id),
      'created_by', r.created_by, 'created_at', r.created_at,
      'pool', (select count(*) from private.raffle_eligible(r.id, r.rule, r.min_hours, r.include_mods, r.allow_past_winners, r.allow_repeat) e where e.can_win),
      'draws', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'login', d.login, 'drawn_at', d.drawn_at,
                 'drawn_by', d.drawn_by, 'given_at', d.given_at, 'total', d.entrants_total) order by d.id)
               from public.raffle_draws d where d.raffle_id = r.id), '[]'::jsonb),
      'discord_channel', r.discord_channel, 'discord_guild', st.guild, 'discord_error', st.error, 'discord_read_at', st.read_at,
      'posts', case when r.rule = 'discord' then coalesce((select jsonb_agg(jsonb_build_object(
                 'id', p.message_id, 'name', coalesce(p.author_name, p.author_login), 'login', p.author_login, 'body', p.body, 'image', p.image_url,
                 'at', p.posted_at, 'status', p.status, 'by', p.decided_by) order by p.status <> 'pending', p.posted_at desc)
               from (select * from public.raffle_discord_posts x where x.raffle_id = r.id and x.status in ('pending', 'approved', 'rejected')
                     order by x.status <> 'pending', x.posted_at desc limit 300) p), '[]'::jsonb) end,
      'posts_pending', (select count(*) from public.raffle_discord_posts p where p.raffle_id = r.id and p.status = 'pending')
    ) order by r.ended_at is not null, r.id desc)
    from public.raffles r left join private.raffle_discord_state st on st.raffle_id = r.id), '[]'::jsonb);
end; $$;

-- Part 'raffle': Discord raffles show their entrants like points raffles.
do $$
declare d text;
begin
  d := pg_get_functiondef('private.raffle_part()'::regprocedure);
  if position('''entries'', case when r.rule = ''points'' then' in d) = 0 or position('''sample'', case when r.rule <> ''points'' then' in d) = 0 then
    raise exception 'raffle_part: unexpected body';
  end if;
  d := replace(d, '''entries'', case when r.rule = ''points'' then', '''entries'', case when r.rule in (''points'', ''discord'') then');
  d := replace(d, '''sample'', case when r.rule <> ''points'' then', '''sample'', case when r.rule not in (''points'', ''discord'') then');
  execute d;
end $$;

-- «Mod test»: test posts for a Discord raffle (they wait on /mod like real ones; nothing goes to Discord).
do $$
declare d text;
begin
  d := pg_get_functiondef('public.mod_test_crowd(text, jsonb)'::regprocedure);
  if position('elsif p_action = ''act'' then' in d) = 0 then raise exception 'mod_test_crowd: unexpected body'; end if;
  d := replace(d, 'elsif p_action = ''act'' then', $x$elsif p_action = 'discord_post' then
    select * into r from public.raffles where id = (p ->> 'raffle')::bigint;
    if not found then raise exception 'raffle_missing' using errcode = 'P0001'; end if;
    if r.ended_at is not null then raise exception 'raffle_ended' using errcode = 'P0001'; end if;
    if r.rule <> 'discord' then raise exception 'raffle_not_discord' using errcode = 'P0001'; end if;
    if r.entries_closed_at is not null then raise exception 'raffle_entries_closed' using errcode = 'P0001'; end if;
    select count(*) into have from private.test_fakes tf join public.viewers v on v.id = tf.id
     where not exists (select 1 from public.raffle_discord_posts x where x.raffle_id = r.id and x.author_id = 'test' || v.twitch_id);
    room := 500 - (select count(*) from private.test_fakes);
    if have < n and room > 0 then perform private.test_crowd(least(n - have, room)); end if;
    for f in select v.twitch_id, v.login, v.display_name from private.test_fakes tf join public.viewers v on v.id = tf.id
              where not exists (select 1 from public.raffle_discord_posts x where x.raffle_id = r.id and x.author_id = 'test' || v.twitch_id)
              order by random() limit n loop
      insert into public.raffle_discord_posts (message_id, raffle_id, author_id, author_login, author_name, body, image_url, posted_at, status)
        values ('test-' || gen_random_uuid()::text, r.id, 'test' || f.twitch_id, f.login, f.display_name,
                (array['Setup-ul meu de gaming', 'Bradul de anul ăsta', 'Pisica mea la stream', 'Fanart', 'Camera mea'])[1 + floor(random() * 5)::int],
                null, clock_timestamp(), 'pending');
      entered := entered + 1;
    end loop;
    if entered = 0 then raise exception 'test_crowd_full' using errcode = 'P0001'; end if;

  elsif p_action = 'act' then$x$);
  execute d;
end $$;

-- Every 15 s while a Discord raffle is open or the bot has something to send.
select cron.schedule('icemaraton-discord', '15 seconds', $$
  select net.http_post(
    url := (select functions_url from private.settings where id = 1) || '/discord-raffle',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-cron-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'cron_secret')
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 25000
  )
  where exists (select 1 from public.raffles r join private.raffle_discord_state st on st.raffle_id = r.id
                 where r.rule = 'discord' and r.ended_at is null and r.entries_closed_at is null)
     or exists (select 1 from private.discord_outbox where done_at is null);
$$);

select private.refresh_parts(array['raffle']);
