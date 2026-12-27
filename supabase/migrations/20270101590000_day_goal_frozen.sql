-- «Obiectivul zilei» (owner, 27 Dec 2026): donations made while the clock is frozen count too, like they already do
-- for the time and for the money raised.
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
     or not exists (select 1 from public.timer t where t.id = 1 and t.status = 'live') then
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

-- Today again from every euro donation since 00:00, also those made during a freeze.
select private.day_goal_roll();
update private.day_goal g set amount = coalesce((select sum(e.quantity) from public.events e
  where e.kind = 'donation' and upper(coalesce(e.currency, 'EUR')) = 'EUR' and e.created_at >= g.since), 0) where g.id = 1;
select private.day_goal_publish();
