-- «Obiectivul zilei» (owner, 26 Dec 2026): the streamer asks for 250 € a day; when it's met he freezes the
-- clock for the night BY HAND, and the next day starts again from 0. One running total of euro donations:
--   · counts only while the marathon is LIVE and the clock is not frozen;
--   · never resets or freezes anything by itself: a moderator or the streamer presses «Resetează» on /mod;
--   · shown by the OBS piece ?part=day (public_state part 'daygoal').
create table private.day_goal (
  id         smallint primary key default 1 check (id = 1),
  target     numeric not null default 250 check (target > 0 and target <= 100000),
  reward     text not null default 'Înghețăm timpul la noapte' check (char_length(reward) between 1 and 40),
  amount     numeric not null default 0 check (amount >= 0),
  since      timestamptz not null default now(),
  reset_by   text
);
alter table private.day_goal enable row level security;
revoke all on private.day_goal from public, anon, authenticated;
insert into private.day_goal (id) values (1);

create or replace function private.day_goal_publish()
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare d jsonb;
begin
  select jsonb_build_object('target', g.target, 'reward', g.reward, 'amount', g.amount, 'since', g.since) into d
    from private.day_goal g where g.id = 1;
  insert into private.state_parts (part, version, data) values ('daygoal', 1, d)
    on conflict (part) do update set version = private.state_parts.version + 1, data = excluded.data, updated_at = now()
      where private.state_parts.data is distinct from excluded.data;
end; $$;

create or replace function private.day_goal_from_event()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  g private.day_goal%rowtype;
begin
  if upper(coalesce(new.currency, 'EUR')) <> 'EUR' or coalesce(new.quantity, 0) <= 0
     or not exists (select 1 from public.timer t where t.id = 1 and t.status = 'live'
                    and (t.paused_until is null or t.paused_until <= now())) then
    return null;
  end if;
  update private.day_goal set amount = amount + new.quantity where id = 1 returning * into g;
  perform private.day_goal_publish();
  if g.amount >= g.target and g.amount - new.quantity < g.target then
    perform private.alert('daygoal', format('Obiectivul zilei e atins: %s € din %s €. %s. Înghețați de mână pe /mod.',
      round(g.amount), round(g.target), g.reward));
  end if;
  return null;
exception when others then
  -- A problem here must never stop a donation from being recorded.
  raise warning 'day_goal: %', sqlerrm;
  return null;
end; $$;

create trigger events_day_goal after insert on public.events
  for each row when (new.kind = 'donation') execute function private.day_goal_from_event();

create or replace function public.mod_day_goal_set(p_target numeric, p_reward text)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  r text := btrim(regexp_replace(coalesce(p_reward, ''), '\s+', ' ', 'g'));
begin
  perform private.require_moderator();
  if p_target is null or not (p_target > 0 and p_target <= 100000) or char_length(r) not between 1 and 40 then
    raise exception 'bad_day_goal' using errcode = 'P0001';
  end if;
  update private.day_goal set target = p_target, reward = r where id = 1;
  perform private.day_goal_publish();
end; $$;

create or replace function public.mod_day_goal_reset()
returns void
language plpgsql
security definer
set search_path to ''
as $$
begin
  perform private.require_moderator();
  update private.day_goal set amount = 0, since = now(), reset_by = private.me_login() where id = 1;
  perform private.day_goal_publish();
end; $$;

revoke all on function private.day_goal_publish(), private.day_goal_from_event() from public, anon, authenticated;
revoke all on function public.mod_day_goal_set(numeric, text), public.mod_day_goal_reset() from public, anon;
grant execute on function public.mod_day_goal_set(numeric, text), public.mod_day_goal_reset() to authenticated, service_role;

select private.day_goal_publish();
