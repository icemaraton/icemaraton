-- Chat bots never get watch time (owner, 19 Dec 2026: «take out bots from top viewers… we dont need that»).
-- Nightbot and StreamElements sat in Top viewers: the chatters list Twitch gives includes bots. credit_watch_time
-- now skips every login in private.bot_logins, so bots are out of Top viewers, the Legende raffle, wheel spins,
-- streaks and the hours raffles. Their minutes so far are deleted. Add a bot: insert its login (lowercase).

create table if not exists private.bot_logins (login text primary key check (login = lower(login)));
insert into private.bot_logins (login) values
  ('nightbot'), ('streamelements'), ('streamlabs'), ('moobot'), ('fossabot'), ('wizebot'), ('sery_bot'),
  ('soundalerts'), ('kofistreambot'), ('streamstickers'), ('botrixoficial'), ('pokemoncommunitygame'),
  ('commanderroot'), ('own3d'), ('blerp'), ('creatisbot'), ('frostytoolsdotcom'), ('tangiabot'), ('dixperbro'),
  ('lumiastream'), ('streamraidersbot'), ('anotherttvviewer'), ('streamcaptainbot'), ('songlistbot')
on conflict do nothing;

create or replace function public.credit_watch_time(p_viewers jsonb, p_minutes integer default 5)
returns integer
language plpgsql
security definer
set search_path to ''
as $function$
declare
  credited integer;
  today    date := (now() at time zone 'Europe/Bucharest')::date;
  v        jsonb;
begin
  if p_minutes is null or p_minutes <= 0 or p_minutes > 60 then
    raise exception 'p_minutes must be between 1 and 60';
  end if;

  -- Bots out (private.bot_logins).
  select coalesce(jsonb_agg(x), '[]'::jsonb) into v
    from jsonb_array_elements(coalesce(p_viewers, '[]'::jsonb)) as x
   where x ->> 'id' is not null and x ->> 'login' is not null
     and not exists (select 1 from private.bot_logins b where b.login = lower(x ->> 'login'));

  with input as (
    select distinct on (x ->> 'id') x ->> 'id' as id, lower(x ->> 'login') as login, x ->> 'name' as name
    from jsonb_array_elements(v) as x
  )
  insert into public.watch_time as w (twitch_id, login, display_name, minutes)
  select id, login, name, p_minutes from input
  on conflict (twitch_id) do update set
    minutes = w.minutes + excluded.minutes,
    login = excluded.login,
    display_name = coalesce(excluded.display_name, w.display_name),
    updated_at = now();
  get diagnostics credited = row_count;

  insert into public.watch_daily as d (twitch_id, day, minutes)
  select distinct on (x ->> 'id') x ->> 'id', today, p_minutes
  from jsonb_array_elements(v) as x
  on conflict (twitch_id, day) do update set minutes = d.minutes + excluded.minutes;

  insert into public.watch_periods as w (twitch_id, period_start, minutes)
  select distinct on (x ->> 'id') x ->> 'id', private.wheel_period(), p_minutes
  from jsonb_array_elements(v) as x
  on conflict (twitch_id, period_start) do update set minutes = w.minutes + excluded.minutes;

  insert into public.stream_samples (chatters) values (credited) on conflict (at) do nothing;
  return credited;
end; $function$;

-- The bots' minutes so far.
delete from public.watch_daily d using public.watch_time w
 where d.twitch_id = w.twitch_id and w.login in (select login from private.bot_logins);
delete from public.watch_periods p using public.watch_time w
 where p.twitch_id = w.twitch_id and w.login in (select login from private.bot_logins);
delete from public.watch_time where login in (select login from private.bot_logins);

select private.refresh_parts(array['boards']);
