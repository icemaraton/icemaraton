-- «Obiectivul zilei» by itself (owner, 27 Dec 2026): a day is 00:00–24:00 Romania time. At midnight the result of
-- the finished day is noted (met or not; STREAMER → De făcut and the card on /mod, until someone presses «Văzut»)
-- and the total starts again from 0. No reset by hand any more: one pressed at 05:20 lost that night's donations.
-- Also a step on the way: at 200 € «Song request ON». Freezing the clock stays by hand; donations made while it is
-- frozen still don't count.
alter table private.day_goal
  add column day date not null default (now() at time zone 'Europe/Bucharest')::date,
  add column step_target numeric,
  add column step_reward text,
  add constraint day_goal_step check (
    (step_target is null and step_reward is null)
    or (step_target > 0 and step_target < target and char_length(step_reward) between 1 and 40)),
  drop column reset_by;

create table private.day_goal_days (
  day       date primary key,
  target    numeric not null,
  reward    text not null,
  amount    numeric not null,
  met       boolean not null,
  seen_at   timestamptz,
  seen_by   text
);
alter table private.day_goal_days enable row level security;
revoke all on private.day_goal_days from public, anon, authenticated;

create or replace function private.day_goal_publish()
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare d jsonb;
begin
  select jsonb_build_object('target', g.target, 'reward', g.reward, 'amount', g.amount, 'since', g.since, 'day', g.day,
      'step', case when g.step_target is null then null else jsonb_build_object('target', g.step_target, 'reward', g.step_reward) end) into d
    from private.day_goal g where g.id = 1;
  insert into private.state_parts (part, version, data) values ('daygoal', 1, d)
    on conflict (part) do update set version = private.state_parts.version + 1, data = excluded.data, updated_at = now()
      where private.state_parts.data is distinct from excluded.data;
end; $$;

/* A new day in Romania: note the finished one, start from 0. Called every minute and before each donation is
   counted, so one at 00:00:05 already belongs to the new day. `p_now` only for tests. */
create or replace function private.day_goal_roll(p_now timestamptz default now())
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  g private.day_goal%rowtype;
  today date := (p_now at time zone 'Europe/Bucharest')::date;
begin
  if not exists (select 1 from private.day_goal where id = 1 and day < today) then return; end if;
  select * into g from private.day_goal where id = 1 for update;
  if g.day >= today then return; end if;
  -- Outside the marathon there is nothing to note.
  if g.amount > 0 or exists (select 1 from public.timer t where t.id = 1 and t.status = 'live') then
    insert into private.day_goal_days (day, target, reward, amount, met)
      values (g.day, g.target, g.reward, g.amount, g.amount >= g.target)
      on conflict (day) do nothing;
  end if;
  update private.day_goal set day = today, amount = 0, since = today::timestamp at time zone 'Europe/Bucharest' where id = 1;
  perform private.day_goal_publish();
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
  perform private.day_goal_roll();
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

drop function public.mod_day_goal_reset();
drop function public.mod_day_goal_set(numeric, text);
create function public.mod_day_goal_set(p_target numeric, p_reward text, p_step_target numeric, p_step_reward text)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  r text := btrim(regexp_replace(coalesce(p_reward, ''), '\s+', ' ', 'g'));
  s text := nullif(btrim(regexp_replace(coalesce(p_step_reward, ''), '\s+', ' ', 'g')), '');
begin
  perform private.require_moderator();
  if p_target is null or not (p_target > 0 and p_target <= 100000) or char_length(r) not between 1 and 40 then
    raise exception 'bad_day_goal' using errcode = 'P0001';
  end if;
  -- No step: both fields empty.
  if (p_step_target is null) <> (s is null)
     or (p_step_target is not null and not (p_step_target > 0 and p_step_target < p_target and char_length(s) <= 40)) then
    raise exception 'bad_day_step' using errcode = 'P0001';
  end if;
  update private.day_goal set target = p_target, reward = r, step_target = p_step_target, step_reward = s where id = 1;
  perform private.day_goal_publish();
end; $$;

/* The last 14 finished days, newest first. */
create function public.mod_day_goal_days()
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
begin
  perform private.require_moderator();
  return coalesce((select jsonb_agg(jsonb_build_object('day', d.day, 'target', d.target, 'reward', d.reward, 'amount', d.amount,
      'met', d.met, 'seen', d.seen_at is not null) order by d.day desc)
    from (select * from private.day_goal_days order by day desc limit 14) d), '[]'::jsonb);
end; $$;

create function public.mod_day_goal_seen(p_day date)
returns void
language plpgsql
security definer
set search_path to ''
as $$
begin
  perform private.require_moderator();
  update private.day_goal_days set seen_at = now(), seen_by = private.me_login() where day = p_day and seen_at is null;
end; $$;

revoke all on function private.day_goal_publish(), private.day_goal_from_event(), private.day_goal_roll(timestamptz) from public, anon, authenticated;
revoke all on function public.mod_day_goal_set(numeric, text, numeric, text), public.mod_day_goal_days(), public.mod_day_goal_seen(date) from public, anon;
grant execute on function public.mod_day_goal_set(numeric, text, numeric, text), public.mod_day_goal_days(), public.mod_day_goal_seen(date) to authenticated, service_role;

-- Today so far: every euro donation since 00:00 (owner), also those from before the reset by hand at 05:20.
update private.day_goal g set
  day = (now() at time zone 'Europe/Bucharest')::date,
  since = date_trunc('day', now() at time zone 'Europe/Bucharest') at time zone 'Europe/Bucharest',
  step_target = 200, step_reward = 'Song request ON',
  amount = coalesce((select sum(e.quantity) from public.events e where e.kind = 'donation' and upper(coalesce(e.currency, 'EUR')) = 'EUR'
    and e.created_at >= date_trunc('day', now() at time zone 'Europe/Bucharest') at time zone 'Europe/Bucharest'), 0)
where g.id = 1;
select private.day_goal_publish();

select cron.schedule('icemaraton-day-goal', '* * * * *', 'select private.day_goal_roll()');
