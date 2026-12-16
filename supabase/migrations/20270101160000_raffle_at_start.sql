-- Points raffles open with the marathon (owner, 16 Dec 2026): «Premiul cel mare» must take entries from the
-- first second of the marathon. A points raffle's reward goes on Twitch only once the timer has left
-- 'upcoming'; the moment it does (auto start or «Pornește acum»), the database calls raffle-reward itself,
-- and every minute it retries a raffle that is still waiting without an error.

-- Not before the start (nothing is recorded before the start, migration 20261227100000).
do $$
declare d text := pg_get_functiondef('public.raffle_reward_plan()'::regprocedure);
        a text := $a$where rule = 'points' and points_cost is not null and entries_closed_at is null and twitch_reward_id is null$a$;
begin
  if position(a in d) = 0 then raise exception 'raffle_reward_plan anchor missing'; end if;
  execute replace(d, a, a || $x$
                 and (private.test_active() or not exists (select 1 from public.timer t where t.status = 'upcoming'))$x$);
end $$;

do $$
declare d text := pg_get_functiondef('public.raffle_redeem(text,text,text,text,text)'::regprocedure);
        a text := $a$if r.entries_closed_at is not null or p_user_id is null or private.test_active() then return 'closed'; end if;$a$;
begin
  if position(a in d) = 0 then raise exception 'raffle_redeem anchor missing'; end if;
  execute replace(d, a, $x$if r.entries_closed_at is not null or p_user_id is null or private.test_active()
     or exists (select 1 from public.timer t where t.status = 'upcoming') then return 'closed'; end if;$x$);
end $$;

-- Call raffle-reward (pg_net, sent after the commit) when a points raffle is waiting to go on Twitch.
-- p_retry: the minute safety net, only raffles without an error that nobody is creating right now.
create or replace function private.raffle_reward_kick(p_retry boolean default false)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.timer t where t.status = 'upcoming') and not private.test_active() then return; end if;
  if not exists (select 1 from public.raffles r
                  where r.rule = 'points' and r.points_cost is not null and r.entries_closed_at is null and r.twitch_reward_id is null
                    and r.ended_at is null
                    and (not p_retry or (r.reward_error is null and (r.reward_creating_at is null or r.reward_creating_at < now() - interval '30 seconds')))) then
    return;
  end if;
  perform net.http_post(
    url := (select s.functions_url from private.settings s where s.id = 1) || '/raffle-reward',
    headers := jsonb_build_object('Content-Type', 'application/json',
                                  'x-cron-secret', (select v.decrypted_secret from vault.decrypted_secrets v where v.name = 'cron_secret')),
    body := '{}'::jsonb,
    timeout_milliseconds := 25000);
end; $$;
revoke all on function private.raffle_reward_kick(boolean) from public, anon, authenticated;

-- The marathon starts: put the points raffles on Twitch at once.
create or replace function private.raffle_on_start() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform private.raffle_reward_kick(false);
  return null;
end; $$;
create trigger raffle_on_start after update of status on public.timer
  for each row when (old.status = 'upcoming' and new.status is distinct from 'upcoming')
  execute function private.raffle_on_start();

-- Safety net every minute.
do $$
declare d text := pg_get_functiondef('private.minute_tick()'::regprocedure);
        a text := $a$    where status = 'live' and ends_at < now() and (paused_until is null or paused_until < now());$a$;
begin
  if position(a in d) = 0 then raise exception 'minute_tick anchor missing'; end if;
  execute replace(d, a, a || E'\n  perform private.raffle_reward_kick(true);');
end $$;
