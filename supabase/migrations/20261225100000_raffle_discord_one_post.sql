-- Discord raffles: one message per person (owner, 11 Dec 2026: «to prevent spam»).
-- While someone's post is pending or approved, anything else they send in the channel is deleted by the
-- bot; a message that isn't a valid post (one image + some text) is deleted too. After a rejection they
-- can post again. Deleted messages aren't stored. The bot also learns to edit its own messages (the rules).

alter table private.discord_outbox drop constraint discord_outbox_kind_check;
alter table private.discord_outbox add constraint discord_outbox_kind_check
  check (kind in ('react', 'unreact', 'say', 'delete', 'edit'));

-- New posts from one channel. p_posts = [{id, author_id, login, name, body, image, at, valid}], oldest first.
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
    insert into public.raffle_discord_posts (message_id, raffle_id, author_id, author_login, author_name, body, image_url, posted_at, status)
      values (x ->> 'id', p_raffle, x ->> 'author_id', left(x ->> 'login', 40), left(x ->> 'name', 60), left(x ->> 'body', 1000),
              case when x ->> 'image' ~ '^https://' then x ->> 'image' end, coalesce((x ->> 'at')::timestamptz, now()), 'pending');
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

-- What the old rule left in open raffles' channels: invalid and duplicate posts go too.
select private.discord_send(r.discord_channel, 'delete', p.message_id, null)
  from public.raffle_discord_posts p join public.raffles r on r.id = p.raffle_id
  where p.status in ('invalid', 'duplicate') and r.rule = 'discord' and r.ended_at is null and r.entries_closed_at is null;
delete from public.raffle_discord_posts p using public.raffles r
  where r.id = p.raffle_id and p.status in ('invalid', 'duplicate') and r.rule = 'discord' and r.ended_at is null and r.entries_closed_at is null;

-- Every 10 s instead of 15 (owner, 11 Dec 2026): about 8,600 Edge Function calls a day while a Discord raffle is open.
select cron.alter_job((select jobid from cron.job where jobname = 'icemaraton-discord'), schedule := '10 seconds');
