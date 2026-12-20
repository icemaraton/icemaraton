-- Wheel: each viewer's own 12 hours (owner, 20 Dec 2026), in place of the fixed 00–12 / 12–24 periods.
-- A watch-time spin is ready when the viewer has at least 2 hours in chat since their last watch-time spin
-- AND 12 hours have passed since that spin. Never spun: 2 hours in chat, no wait. Still at most one held.
-- Bonus spins (secret codes) come on top and don't start a new 12 hours.

create table private.wheel_cycle (
  twitch_id text primary key,
  minutes   integer not null default 0,   -- chat minutes since the last watch-time spin
  next_at   timestamptz                   -- last watch-time spin + 12 h (null: no wait)
);
alter table private.wheel_cycle enable row level security;

-- Starting point (at apply time):
--  · a spin waiting (old rule): ready now (120 min, no wait);
--  · spun before: 12 h from the last watch-time spin; minutes = chat since then, from the per-period rows
--    (rows that started after the spin, plus the spin's own period unless that row is the one that earned it);
--  · never spun: the current period's minutes (progress so far).
insert into private.wheel_cycle (twitch_id, minutes, next_at)
select w.twitch_id,
       case when private.wheel_saved(w.twitch_id) > 0 then 120
            when l.at is null then coalesce((select p.minutes from public.watch_periods p
                                              where p.twitch_id = w.twitch_id and p.period_start = private.wheel_period()), 0)
            else coalesce((select sum(p.minutes) from public.watch_periods p
                            where p.twitch_id = w.twitch_id
                              and (p.period_start > l.at
                                   or (p.period_start = private.wheel_period(l.at) and p.minutes < 120))), 0)::integer end,
       case when private.wheel_saved(w.twitch_id) > 0 or l.at is null then null else l.at + interval '12 hours' end
  from (select distinct twitch_id from public.watch_periods
        union select distinct twitch_id from public.spins where not bonus) w
  left join lateral (select max(s.created_at) as at from public.spins s where s.twitch_id = w.twitch_id and not s.bonus) l on true
 where w.twitch_id is not null;

-- Chat time feeds the counter (credit_watch_time and «Mod test» write watch_periods).
create or replace function private.watch_period_cycle() returns trigger
language plpgsql security definer set search_path = '' as $$
declare d integer := new.minutes - case when tg_op = 'UPDATE' then old.minutes else 0 end;
begin
  if d > 0 then
    insert into private.wheel_cycle as c (twitch_id, minutes) values (new.twitch_id, d)
      on conflict (twitch_id) do update set minutes = c.minutes + excluded.minutes;
  end if;
  return null;
end; $$;
create trigger watch_period_cycle after insert or update of minutes on public.watch_periods
  for each row execute function private.watch_period_cycle();

-- The old freeze isn't needed: the counter starts from zero at each spin.
drop trigger if exists watch_period_hold on public.watch_periods;

-- A watch-time spin starts the viewer's next 12 hours.
create or replace function private.spin_cycle() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if not new.bonus and new.twitch_id is not null then
    insert into private.wheel_cycle as c (twitch_id, minutes, next_at) values (new.twitch_id, 0, new.created_at + interval '12 hours')
      on conflict (twitch_id) do update set minutes = 0, next_at = excluded.next_at;
  end if;
  return null;
end; $$;
create trigger spin_cycle after insert on public.spins for each row execute function private.spin_cycle();

create or replace function private.wheel_saved(p_twitch_id text) returns integer
language sql stable security definer set search_path = '' as $$
  select coalesce((select case when c.minutes >= 120 and (c.next_at is null or c.next_at <= now()) then 1 else 0 end
                     from private.wheel_cycle c where c.twitch_id = p_twitch_id), 0);
$$;

-- ready_at: when the next spin can come (only while the 12 hours run).
drop function public.wheel_status();
create function public.wheel_status()
returns table(minutes_now integer, minutes_needed integer, spun_now boolean, saved_spins integer, spins_available integer, bonus_spins integer, ready_at timestamptz)
language sql stable security definer set search_path = '' as $$
  with me as (
    select v.bonus_spins, coalesce(c.minutes, 0) as m, c.next_at,
           private.wheel_saved(v.twitch_id) as saved,
           (select t.status from public.timer t where t.id = 1) = 'live' as is_live
      from public.viewers v left join private.wheel_cycle c on c.twitch_id = v.twitch_id
     where v.id = (select auth.uid()))
  select m, 120, m >= 120 and saved = 0, saved,
         case when is_live then saved + bonus_spins else 0 end, bonus_spins,
         case when next_at > now() then next_at end
    from me;
$$;
revoke all on function public.wheel_status() from public, anon;
grant execute on function public.wheel_status() to authenticated, service_role;

-- spin(): «not enough» reads the same counter; my_state: readyAt for the site.
do $$
declare src text; a text; b text;
begin
  src := pg_get_functiondef('public.spin()'::regprocedure);
  a := 'select w.minutes into watched from public.watch_periods w where w.twitch_id = me.twitch_id and w.period_start = private.wheel_period();';
  b := 'select c.minutes into watched from private.wheel_cycle c where c.twitch_id = me.twitch_id;';
  if position(a in src) = 0 then raise exception 'spin() changed: % not found', a; end if;
  execute replace(src, a, b);

  src := pg_get_functiondef('private.my_state_base(integer)'::regprocedure);
  a := $q$'spunNow', coalesce((w ->> 'spun_now')::boolean, false),$q$;
  b := $q$'spunNow', coalesce((w ->> 'spun_now')::boolean, false),
    'readyAt', w ->> 'ready_at',$q$;
  if position(a in src) = 0 then raise exception 'my_state_base changed: % not found', a; end if;
  execute replace(src, a, b);
end $$;
