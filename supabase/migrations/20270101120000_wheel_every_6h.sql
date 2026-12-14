-- Wheel for everyone, every 6 hours (owner, 14 Dec 2026).
-- Not only subscribers: every viewer logged in with Twitch. 2 hours in chat within one 6-hour period
-- (00–06, 06–12, 12–18, 18–24 Romania time) = 1 spin. An earned spin is kept until it is used
-- (at most one per period). Bonus spins from secret codes stay as they were.

-- The start of the 6-hour period (Romania time) that `p_at` falls in.
create or replace function private.wheel_period(p_at timestamptz default now())
returns timestamptz language sql stable set search_path = '' as $$
  select (date_trunc('day', p_at at time zone 'Europe/Bucharest')
          + make_interval(hours => (extract(hour from p_at at time zone 'Europe/Bucharest')::integer / 6) * 6))
         at time zone 'Europe/Bucharest';
$$;

-- Minutes in chat per viewer per period (watch_daily stays for the loyalty badges and Top viewers).
create table public.watch_periods (
  twitch_id    text not null,
  period_start timestamptz not null,
  minutes      integer not null default 0,
  primary key (twitch_id, period_start)
);
alter table public.watch_periods enable row level security;
revoke all on public.watch_periods from anon, authenticated;

-- Spins earned and not used yet: one per period with 2 hours, minus the spins already taken (bonus spins apart).
create or replace function private.wheel_saved(p_twitch_id text)
returns integer language sql stable security definer set search_path = '' as $$
  select greatest(0,
    (select count(*) from public.watch_periods w where w.twitch_id = p_twitch_id and w.minutes >= 120)
    - (select count(*) from public.spins s where s.twitch_id = p_twitch_id and not s.bonus))::integer;
$$;

-- Chat presence (every 5 minutes) also counts toward the current period.
do $$
declare d text := pg_get_functiondef('public.credit_watch_time(jsonb,integer)'::regprocedure);
        a text := $a$  insert into public.stream_samples (chatters) values (credited) on conflict (at) do nothing;$a$;
begin
  if position(a in d) = 0 then raise exception 'credit_watch_time anchor missing'; end if;
  execute replace(d, a, $x$  insert into public.watch_periods as w (twitch_id, period_start, minutes)
  select distinct on (x ->> 'id') x ->> 'id', private.wheel_period(), p_minutes
  from jsonb_array_elements(coalesce(p_viewers, '[]'::jsonb)) as x
  where x ->> 'id' is not null and x ->> 'login' is not null
  on conflict (twitch_id, period_start) do update set minutes = w.minutes + excluded.minutes;

$x$ || a);
end $$;

-- Mod test «Eu: +2 h privit» counts toward the current period too.
do $$
declare d text := pg_get_functiondef('public.mod_test(text,jsonb)'::regprocedure);
        a text := $a$        on conflict (twitch_id, day) do update set minutes = public.watch_daily.minutes + excluded.minutes;
    when 'stream' then$a$;
begin
  if position(a in d) = 0 then raise exception 'mod_test anchor missing'; end if;
  execute replace(d, a, replace(a, $y$    when 'stream' then$y$, $x$      insert into public.watch_periods (twitch_id, period_start, minutes) values (me.twitch_id, private.wheel_period(), mins)
        on conflict (twitch_id, period_start) do update set minutes = public.watch_periods.minutes + excluded.minutes;
    when 'stream' then$x$));
end $$;

-- What the site shows the viewer.
drop function public.wheel_status();
create function public.wheel_status()
returns table(minutes_now integer, minutes_needed integer, spun_now boolean, saved_spins integer, spins_available integer, bonus_spins integer)
language sql stable security definer set search_path = '' as $$
  with me as (
    select v.bonus_spins,
           coalesce((select w.minutes from public.watch_periods w
                     where w.twitch_id = v.twitch_id and w.period_start = private.wheel_period()), 0) as minutes_now,
           private.wheel_saved(v.twitch_id) as saved,
           (select t.status from public.timer t where t.id = 1) = 'live' as is_live
    from public.viewers v where v.id = (select auth.uid())
  )
  select minutes_now, 120, minutes_now >= 120 and saved = 0, saved,
         case when is_live then saved + bonus_spins else 0 end, bonus_spins
  from me;
$$;
revoke all on function public.wheel_status() from public, anon;
grant execute on function public.wheel_status() to authenticated;

do $$
declare d text := pg_get_functiondef('private.my_state_base(integer)'::regprocedure);
        a text := $a$'minutesToday', coalesce((w ->> 'minutes_today')::integer, 0)$a$;
        b text := $b$'spunToday', coalesce((w ->> 'spun_today')::boolean, false)$b$;
begin
  if position(a in d) = 0 or position(b in d) = 0 then raise exception 'my_state_base anchor missing'; end if;
  d := replace(d, a, $x$'minutesNow', coalesce((w ->> 'minutes_now')::integer, 0)$x$);
  execute replace(d, b, $x$'spunNow', coalesce((w ->> 'spun_now')::boolean, false)$x$);
end $$;

-- The spin itself: a saved spin first, else a bonus spin; no subscriber check.
do $$
declare d text := pg_get_functiondef('public.spin()'::regprocedure);
        a text := $a$  select d.minutes into watched from public.watch_daily d where d.twitch_id = me.twitch_id and d.day = today;
  daily_ok := me.is_subscriber and coalesce(watched, 0) >= 120
    and not exists (select 1 from public.spins s where s.twitch_id = me.twitch_id and s.bonus = false
                    and (s.created_at at time zone 'Europe/Bucharest')::date = today);$a$;
        b text := $b$    elsif not me.is_subscriber then
      raise exception 'not_subscriber' using errcode = 'P0001';
$b$;
        c text := $c$  daily_ok      boolean;$c$;
        e text := $e$(case when use_bonus then me.bonus_spins - 1 else me.bonus_spins end)::integer$e$;
begin
  if position(a in d) = 0 or position(b in d) = 0 or position(c in d) = 0 or position(e in d) = 0 then
    raise exception 'spin anchor missing';
  end if;
  d := replace(d, a, $x$  select w.minutes into watched from public.watch_periods w where w.twitch_id = me.twitch_id and w.period_start = private.wheel_period();
  saved := private.wheel_saved(me.twitch_id);
  daily_ok := saved > 0;$x$);
  d := replace(d, b, '');
  d := replace(d, c, c || $x$
  saved         integer;$x$);
  execute replace(d, e, $x$(case when use_bonus then me.bonus_spins - 1 else me.bonus_spins + saved - 1 end)::integer$x$);
end $$;
