-- Wheel: one spin per 12 hours instead of 6 (owner, 20 Dec 2026: «too frequent»).
-- Periods 00–12 and 12–24 Romania time from 21 Dec 2026 00:00; before that the 6-hour periods stay,
-- so the 18–24 period running when this was applied ends as it started (no minutes lost or moved).
-- 2 hours in chat within a period = 1 spin, still at most one held (wheel_saved, watch_period_hold).
create or replace function private.wheel_period(p_at timestamptz default now())
returns timestamptz language sql stable set search_path = '' as $$
  select (date_trunc('day', p_at at time zone 'Europe/Bucharest')
          + make_interval(hours => (extract(hour from p_at at time zone 'Europe/Bucharest')::integer / x.span) * x.span))
         at time zone 'Europe/Bucharest'
    from (select case when p_at >= timestamptz '2026-12-21 00:00:00+02' then 12 else 6 end as span) x;
$$;
