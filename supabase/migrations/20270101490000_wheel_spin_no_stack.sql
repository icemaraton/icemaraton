-- Watch-time spins don't stack (owner, 20 Dec 2026): a viewer holds at most one unused spin.
-- While it waits, time in chat doesn't count toward the next one; the 2 hours (still within one
-- 6-hour period) start counting only after the viewer spins. Bonus spins from secret codes are
-- apart and still add up.

-- Spins that were stacked before this change and are taken away (all but one).
create table if not exists private.wheel_forfeit (
  twitch_id text primary key,
  spins     integer not null,
  at        timestamptz not null default now()
);
revoke all on private.wheel_forfeit from public, anon, authenticated;

-- Earned spins minus used and taken away ones, never more than one waiting.
create or replace function private.wheel_saved(p_twitch_id text)
returns integer language sql stable security definer set search_path = '' as $$
  select greatest(0, least(1,
    (select count(*) from public.watch_periods w where w.twitch_id = p_twitch_id and w.minutes >= 120)
    - (select count(*) from public.spins s where s.twitch_id = p_twitch_id and not s.bonus)
    - coalesce((select f.spins from private.wheel_forfeit f where f.twitch_id = p_twitch_id), 0)))::integer;
$$;

-- Today's stacks: keep one, take the rest away.
insert into private.wheel_forfeit (twitch_id, spins)
select x.twitch_id, x.n - 1
  from (select w.twitch_id,
               count(*) filter (where w.minutes >= 120)
               - (select count(*) from public.spins s where s.twitch_id = w.twitch_id and not s.bonus) as n
          from public.watch_periods w group by w.twitch_id) x
 where x.n > 1
on conflict (twitch_id) do update set spins = private.wheel_forfeit.spins + excluded.spins, at = now();

-- Whoever has a spin waiting starts the current period from zero (it counts after the spin).
update public.watch_periods w
   set minutes = 0
 where w.period_start = private.wheel_period() and w.minutes < 120
   and private.wheel_saved(w.twitch_id) > 0;

-- Chat time (credit_watch_time, Mod test «+2 h») doesn't count while a spin waits.
create or replace function private.watch_period_hold()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if (tg_op = 'INSERT' or old.minutes < 120) and private.wheel_saved(new.twitch_id) > 0 then
    new.minutes := case when tg_op = 'INSERT' then 0 else old.minutes end;
  end if;
  return new;
end; $$;

drop trigger if exists watch_period_hold on public.watch_periods;
create trigger watch_period_hold before insert or update of minutes on public.watch_periods
  for each row execute function private.watch_period_hold();
