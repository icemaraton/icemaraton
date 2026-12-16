-- Wheel «Self timeout» done by itself (owner, 16 Dec 2026: 10 minutes). A slice whose label has the word «timeout»
-- queues the viewer here at the spin; the Edge Function wheel-timeout times them out in Twitch chat with the
-- streamer's token (moderator:manage:banned_users, he reconnects once) and marks the win given. Not for moderators or
-- the streamer (Twitch refuses), nor during «Mod test»: those wins stay in «De dat». Failed sends are retried every
-- minute for 10 minutes; after that the win stays in «De dat» for a person.

create table if not exists private.wheel_timeouts (
  spin_id     bigint primary key references public.spins(id) on delete cascade,
  twitch_id   text not null,
  login       text,
  created_at  timestamptz not null default now(),
  sending_at  timestamptz,
  tries       integer not null default 0,
  done_at     timestamptz,
  error       text
);

create or replace function private.wheel_timeout_kick()
returns void language plpgsql security definer set search_path to '' as $$
begin
  if not exists (select 1 from private.wheel_timeouts w
                 where w.done_at is null and w.created_at > now() - interval '10 minutes'
                   and (w.sending_at is null or w.sending_at < now() - interval '30 seconds')) then
    return;
  end if;
  perform net.http_post(
    url := (select s.functions_url from private.settings s where s.id = 1) || '/wheel-timeout',
    headers := jsonb_build_object('Content-Type', 'application/json',
                                  'x-cron-secret', (select v.decrypted_secret from vault.decrypted_secrets v where v.name = 'cron_secret')),
    body := '{}'::jsonb,
    timeout_milliseconds := 25000);
end; $$;
revoke all on function private.wheel_timeout_kick() from public, anon, authenticated;

-- For the Edge Function (service role): what to send now, claimed so two runs don't send twice.
create or replace function public.wheel_timeout_plan()
returns jsonb language plpgsql security definer set search_path to '' as $$
declare items jsonb;
begin
  with c as (
    update private.wheel_timeouts w set sending_at = now(), tries = w.tries + 1
      where w.done_at is null and w.created_at > now() - interval '10 minutes'
        and (w.sending_at is null or w.sending_at < now() - interval '30 seconds')
      returning w.spin_id, w.twitch_id)
  select coalesce(jsonb_agg(jsonb_build_object('spin', c.spin_id, 'user', c.twitch_id)), '[]'::jsonb) into items from c;
  return jsonb_build_object('items', items, 'seconds', 600, 'reason', 'Roata lui Lucky: Self timeout');
end; $$;
revoke all on function public.wheel_timeout_plan() from public, anon, authenticated;
grant execute on function public.wheel_timeout_plan() to service_role;

create or replace function public.wheel_timeout_done(p jsonb)
returns void language plpgsql security definer set search_path to '' as $$
declare x jsonb;
begin
  for x in select * from jsonb_array_elements(coalesce(p, '[]'::jsonb)) loop
    if coalesce((x ->> 'ok')::boolean, false) then
      update private.wheel_timeouts set done_at = now(), error = null where spin_id = (x ->> 'spin')::bigint;
      update public.spins set fulfilled_at = coalesce(fulfilled_at, now()) where id = (x ->> 'spin')::bigint;
    else
      update private.wheel_timeouts set error = left(coalesce(x ->> 'error', 'failed'), 200) where spin_id = (x ->> 'spin')::bigint;
    end if;
  end loop;
end; $$;
revoke all on function public.wheel_timeout_done(jsonb) from public, anon, authenticated;
grant execute on function public.wheel_timeout_done(jsonb) to service_role;

-- The spin queues it (after the wheel-minute block of migration 20270101270000).
do $$
declare
  def text := pg_get_functiondef('public.spin()'::regprocedure);
  a text := $q$  if mins > 0 then
    perform public.record_event($q$;
begin
  if (length(def) - length(replace(def, a, ''))) / length(a) <> 1 then raise exception 'spin anchor'; end if;
  execute replace(def, a, $q$  -- «Self timeout» (owner, 16 Dec 2026): 10 minutes in Twitch chat, sent by the wheel-timeout Edge Function.
  if p.is_win and p.raffle_id is null and coalesce(mins, 0) = 0 and not private.test_active()
     and (coalesce(p.short_label, '') ~* '\mtimeout\M' or coalesce(p.full_label, '') ~* '\mtimeout\M')
     and not coalesce(me.is_moderator, false)
     and me.twitch_id is distinct from (select s.broadcaster_id from private.settings s where s.id = 1) then
    insert into private.wheel_timeouts (spin_id, twitch_id, login) values (new_id, me.twitch_id, me.login);
    perform private.wheel_timeout_kick();
  end if;
$q$ || a);
end $$;

-- Retries ride on the minute tick.
do $$
declare
  def text := pg_get_functiondef('private.minute_tick()'::regprocedure);
  a text := '  perform private.raffle_reward_kick(true);';
begin
  if (length(def) - length(replace(def, a, ''))) / length(a) <> 1 then raise exception 'minute_tick anchor'; end if;
  execute replace(def, a, a || E'\n  perform private.wheel_timeout_kick();');
end $$;

-- /mod: «canTimeout» next to «canWrite», so the checklist asks the streamer to reconnect once.
do $$
declare
  def text := pg_get_functiondef('public.mod_chat_status'::regproc);
  a text := $q$'canWrite', coalesce((tok -> 'scopes') ? 'user:write:chat', false)$q$;
begin
  if (length(def) - length(replace(def, a, ''))) / length(a) <> 1 then raise exception 'mod_chat_status anchor'; end if;
  execute replace(def, a, a || $q$, 'canTimeout', coalesce((tok -> 'scopes') ? 'moderator:manage:banned_users', false)$q$);
end $$;
