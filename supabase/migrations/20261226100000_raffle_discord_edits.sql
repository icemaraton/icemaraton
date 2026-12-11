-- Discord raffles: edited and deleted posts (owner, 11 Dec 2026). Discord can't stop edits, so the bot
-- watches the posts that are waiting or approved: the channel's last 100 messages every run, the whole
-- channel every 2 minutes.
--   edited, still one image + some text → back to waiting (off the list until approved again; /mod shows
--                                          the new text and «editată»);
--   edited into no image or no text      → the message is deleted and the person is out (can post again);
--   deleted                              → the person is out (can post again).
-- Rejected posts: edits are ignored.

alter table public.raffle_discord_posts add column edited_at timestamptz;
alter table private.raffle_discord_state add column scan_at timestamptz;

-- The plan also says, per raffle, which posts to watch and whether the whole channel is due a scan.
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
    'raffles', coalesce((select jsonb_agg(jsonb_build_object('id', st.raffle_id, 'channel', st.channel, 'guild', st.guild, 'cursor', st.cursor,
                 'scan', st.scan_at is null or st.scan_at < now() - interval '2 minutes',
                 'live', coalesce((select jsonb_agg(p.message_id) from public.raffle_discord_posts p
                                   where p.raffle_id = st.raffle_id and p.status in ('pending', 'approved') and p.message_id ~ '^[0-9]+$'), '[]'::jsonb))
                 order by st.raffle_id)
               from private.raffle_discord_state st where st.raffle_id = any (rids)), '[]'::jsonb),
    'outbox', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'channel', channel_id, 'kind', kind, 'message', message_id,
                 'emoji', emoji, 'content', content, 'mention', mention) order by id)
               from private.discord_outbox where id = any (oids)), '[]'::jsonb));
end; $$;
revoke all on function public.discord_raffle_plan() from public, anon, authenticated;
grant execute on function public.discord_raffle_plan() to service_role;

-- New posts keep the time of an edit made before the bot read them (so it isn't taken for a later edit).
create or replace function public.discord_raffle_posts(p_raffle bigint, p_cursor text, p_posts jsonb, p_error text default null, p_guild text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  r public.raffles%rowtype;
  x jsonb;
  added integer := 0;
  deleted integer := 0;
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
    if not coalesce((x ->> 'valid')::boolean, false)
       or exists (select 1 from public.raffle_discord_posts p where p.raffle_id = p_raffle and p.author_id = x ->> 'author_id'
                    and p.status in ('pending', 'approved')) then
      perform private.discord_send(r.discord_channel, 'delete', x ->> 'id', null);
      deleted := deleted + 1;
      continue;
    end if;
    insert into public.raffle_discord_posts (message_id, raffle_id, author_id, author_login, author_name, body, image_url, posted_at, status, edited_at)
      values (x ->> 'id', p_raffle, x ->> 'author_id', left(x ->> 'login', 40), left(x ->> 'name', 60), left(x ->> 'body', 1000),
              case when x ->> 'image' ~ '^https://' then x ->> 'image' end, coalesce((x ->> 'at')::timestamptz, now()), 'pending',
              nullif(x ->> 'edited', '')::timestamptz);
    perform private.discord_send(r.discord_channel, 'react', x ->> 'id', '👀');
    added := added + 1;
  end loop;
  if added > 0 then
    perform private.alert('discord', format('Tombola «%s»: postări noi de aprobat pe /mod (PREMII → Tombole).', r.prize), interval '15 minutes');
  end if;
  return jsonb_build_object('added', added, 'deleted', deleted);
end; $$;
revoke all on function public.discord_raffle_posts(bigint, text, jsonb, text, text) from public, anon, authenticated;
grant execute on function public.discord_raffle_posts(bigint, text, jsonb, text, text) to service_role;

-- What the bot saw of the watched posts. p_changes = [{id, kind: 'edited', edited, valid, body} | {id, kind: 'deleted'}];
-- p_full = the whole channel was read (sets the time of the last full scan).
create or replace function public.discord_raffle_sync(p_raffle bigint, p_changes jsonb, p_full boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  r public.raffles%rowtype;
  p public.raffle_discord_posts%rowtype;
  x jsonb;
  tid text;
  updated integer := 0;
  repended integer := 0;
  dropped integer := 0;
begin
  select * into r from public.raffles where id = p_raffle for update;
  if not found or r.rule <> 'discord' or r.ended_at is not null or r.entries_closed_at is not null or private.test_active() then
    return jsonb_build_object('updated', 0);
  end if;
  if p_full then update private.raffle_discord_state set scan_at = now() where raffle_id = p_raffle; end if;
  for x in select * from jsonb_array_elements(coalesce(p_changes, '[]'::jsonb)) loop
    select * into p from public.raffle_discord_posts
      where message_id = x ->> 'id' and raffle_id = p_raffle and status in ('pending', 'approved') for update;
    continue when not found;
    tid := 'discord:' || p.author_id;
    if x ->> 'kind' = 'deleted' then
      delete from public.raffle_entries where raffle_id = p_raffle and twitch_id = tid;
      delete from public.raffle_discord_posts where message_id = p.message_id;
      dropped := dropped + 1;
    elsif x ->> 'kind' = 'edited' and coalesce(x ->> 'edited', '') <> ''
          and (p.edited_at is null or p.edited_at <> (x ->> 'edited')::timestamptz) then
      if not coalesce((x ->> 'valid')::boolean, false) then
        delete from public.raffle_entries where raffle_id = p_raffle and twitch_id = tid;
        delete from public.raffle_discord_posts where message_id = p.message_id;
        perform private.discord_send(r.discord_channel, 'delete', p.message_id, null);
        dropped := dropped + 1;
      else
        update public.raffle_discord_posts set body = left(x ->> 'body', 1000), edited_at = (x ->> 'edited')::timestamptz,
            status = 'pending', decided_by = null, decided_at = null
          where message_id = p.message_id;
        if p.status = 'approved' then
          delete from public.raffle_entries where raffle_id = p_raffle and twitch_id = tid;
          perform private.discord_send(r.discord_channel, 'unreact', p.message_id, '✅');
          perform private.discord_send(r.discord_channel, 'react', p.message_id, '👀');
          repended := repended + 1;
        end if;
        updated := updated + 1;
      end if;
    end if;
  end loop;
  if repended > 0 then
    perform private.alert('discord', format('Tombola «%s»: postări editate, de aprobat din nou pe /mod (PREMII → Tombole).', r.prize), interval '15 minutes');
  end if;
  return jsonb_build_object('updated', updated, 'repended', repended, 'dropped', dropped);
end; $$;
revoke all on function public.discord_raffle_sync(bigint, jsonb, boolean) from public, anon, authenticated;
grant execute on function public.discord_raffle_sync(bigint, jsonb, boolean) to service_role;

-- /mod: each post says when it was edited.
do $m$
declare d text;
begin
  d := pg_get_functiondef('public.mod_raffles'::regproc);
  if position('''by'', p.decided_by)' in d) = 0 then raise exception 'mod_raffles: anchor not found'; end if;
  execute replace(d, '''by'', p.decided_by)', '''by'', p.decided_by, ''edited'', p.edited_at)');
end $m$;
