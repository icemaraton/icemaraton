-- Top viewers (owner, 20 Dec 2026):
-- 1. Shows hours and minutes: the 'loyal' part also sends each viewer's minutes in chat («4 h 45 min» on the site).
-- 2. Ties: viewers with the same time in chat are ordered by their current streak (days in a row in chat), then by who
--    first came to chat during the marathon (first watch period), then by Twitch id. The same order picks the Top viewers
--    places in «Tombola Legendelor» (private.legends_pool). Everyone tied with the 10th (40th / 60th candidate) is
--    considered, so a tie at the cut-off never drops someone arbitrarily.
do $$
declare d text; old text; new text;
begin
  d := pg_get_functiondef('private.compute_part_v3(text)'::regprocedure);
  old := $o$  when 'loyal' then
    return coalesce((select jsonb_agg(jsonb_build_object('name', n, 'hours', (l ->> 'hours')::integer, 'streak', (l ->> 'streak')::integer,
        'badges', l -> 'badges') order by minutes desc)
      from (select n, minutes, private.loyalty(twitch_id) as l from (
              select twitch_id, minutes, public.public_name(login, display_name) as n
              from public.watch_time where minutes >= 60 order by minutes desc limit 40) x
            where n <> 'Anonim' order by minutes desc limit 10) y), '[]'::jsonb);$o$;
  new := $n$  when 'loyal' then
    return coalesce((select jsonb_agg(jsonb_build_object('name', n, 'hours', (l ->> 'hours')::integer, 'minutes', minutes,
        'streak', (l ->> 'streak')::integer, 'badges', l -> 'badges') order by rk)
      from (select n, minutes, l, row_number() over (order by minutes desc, (l ->> 'streak')::integer desc, first_at, twitch_id) as rk
              from (select w.twitch_id, w.minutes, public.public_name(w.login, w.display_name) as n, private.loyalty(w.twitch_id) as l,
                           (select min(p.period_start) from public.watch_periods p where p.twitch_id = w.twitch_id) as first_at
                      from public.watch_time w
                     where w.minutes >= 60
                       and w.minutes >= coalesce((select x.minutes from public.watch_time x order by x.minutes desc offset 39 limit 1), 0)) x
             where n <> 'Anonim') y
     where rk <= 10), '[]'::jsonb);$n$;
  if (length(d) - length(replace(d, old, ''))) / length(old) <> 1 then raise exception 'loyal branch not found exactly once'; end if;
  execute replace(d, old, new);

  d := pg_get_functiondef('private.legends_pool(boolean)'::regprocedure);
  old := $o$row_number() over (order by y.minutes desc, y.twitch_id) as rn$o$;
  new := $n$row_number() over (order by y.minutes desc, (private.loyalty(y.twitch_id) ->> 'streak')::integer desc,
                                     (select min(p.period_start) from public.watch_periods p where p.twitch_id = y.twitch_id), y.twitch_id) as rn$n$;
  if (length(d) - length(replace(d, old, ''))) / length(old) <> 1 then raise exception 'legends order not found exactly once'; end if;
  d := replace(d, old, new);
  old := $o$where w.minutes >= 60 order by w.minutes desc limit 60) y$o$;
  new := $n$where w.minutes >= 60
               and w.minutes >= coalesce((select x.minutes from public.watch_time x order by x.minutes desc offset 59 limit 1), 0)) y$n$;
  if (length(d) - length(replace(d, old, ''))) / length(old) <> 1 then raise exception 'legends candidates not found exactly once'; end if;
  execute replace(d, old, new);
end $$;

select private.refresh_parts(array['loyal']);
