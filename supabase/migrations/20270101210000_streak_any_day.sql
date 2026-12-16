-- Streak days without a minimum (owner, 16 Dec 2026: «each viewer count should start the moment they are on the
-- twitch chat»). A day counts for the streak («N zile la rând», «Serie de 7 zile») as soon as the viewer is seen in
-- chat that day (watch_daily.minutes > 0, i.e. one 5-minute watch sample), instead of 30+ minutes.
-- Patches the two places that had the 30-minute rule: private.loyalty (the viewer's own) and
-- private.compute_part_v3 (the public Top viewers part). Each anchor must be there exactly once.

do $$
declare
  f text;
  n int;
  a text;
begin
  -- private.loyalty
  f := pg_get_functiondef('private.loyalty(text)'::regprocedure);
  a := 'from public.watch_daily where twitch_id = p_twitch_id and minutes >= 30' || chr(10);
  n := (length(f) - length(replace(f, a, ''))) / length(a);
  if n <> 1 then raise exception 'loyalty anchor found % times', n; end if;
  execute replace(f, a, 'from public.watch_daily where twitch_id = p_twitch_id and minutes > 0' || chr(10));

  -- private.compute_part_v3
  select pg_get_functiondef(p.oid) into f from pg_proc p join pg_namespace s on s.oid = p.pronamespace
   where s.nspname = 'private' and p.proname = 'compute_part_v3';
  a := 'from public.watch_daily where minutes >= 30' || chr(10);
  n := (length(f) - length(replace(f, a, ''))) / length(a);
  if n <> 1 then raise exception 'compute_part_v3 anchor found % times', n; end if;
  execute replace(f, a, 'from public.watch_daily where minutes > 0' || chr(10));
end $$;

-- Cached public parts pick it up on their next refresh; rebuild the loyal list now.
select private.refresh_parts(array['loyal']);
