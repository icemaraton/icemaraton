-- «Ziua 1 OG» (owner, 21 Dec 2026): the marathon started early, 19 Dec 2026 at 22:48, so the badge's day was
-- 19 Dec and only that last hour counted; the badge says «În chat pe 20 decembrie». Now: in chat on the start
-- day or the day after (Romania time). Same rule for the site's per-badge counts.
do $$
declare d text;
begin
  d := pg_get_functiondef('private.loyalty'::regproc);
  if position('and w.day = (t.starts_at at time zone ''Europe/Bucharest'')::date) as og' in d) = 0 then
    raise exception 'loyalty: og text not found';
  end if;
  execute replace(d, 'and w.day = (t.starts_at at time zone ''Europe/Bucharest'')::date) as og',
    'and w.day between (t.starts_at at time zone ''Europe/Bucharest'')::date
                              and (t.starts_at at time zone ''Europe/Bucharest'')::date + 1) as og');

  d := pg_get_functiondef('private.compute_part_v3'::regproc);
  if position('from public.watch_daily where day = start_day) end' in d) = 0 then
    raise exception 'compute_part_v3: og text not found';
  end if;
  execute replace(d, 'from public.watch_daily where day = start_day) end',
    'from public.watch_daily where day between start_day and start_day + 1) end');
end $$;
