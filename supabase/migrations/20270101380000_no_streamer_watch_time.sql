-- The streamer never gets watch time (owner, 19 Dec 2026): he was in Top viewers. Same place as the bots
-- (20270101370000): credit_watch_time skips the broadcaster login, so he is out of Top viewers, streaks and
-- every list built from watch time (the Legende raffle and the hours raffles already left him out). His minutes
-- so far are deleted.
do $$
declare
  def text;
  a text := 'and not exists (select 1 from private.bot_logins b where b.login = lower(x ->> ''login''));';
begin
  def := pg_get_functiondef('public.credit_watch_time(jsonb, integer)'::regprocedure);
  if (length(def) - length(replace(def, a, ''))) / length(a) <> 1 then raise exception 'credit_watch_time anchor'; end if;
  execute replace(def, a, 'and not exists (select 1 from private.bot_logins b where b.login = lower(x ->> ''login''))
     and lower(x ->> ''login'') is distinct from (select lower(btrim(s.broadcaster_login)) from private.settings s where s.id = 1);');
end $$;

delete from public.watch_daily d using public.watch_time w, private.settings s
 where s.id = 1 and d.twitch_id = w.twitch_id and w.login = lower(btrim(s.broadcaster_login));
delete from public.watch_periods p using public.watch_time w, private.settings s
 where s.id = 1 and p.twitch_id = w.twitch_id and w.login = lower(btrim(s.broadcaster_login));
delete from public.watch_time w using private.settings s where s.id = 1 and w.login = lower(btrim(s.broadcaster_login));

select private.refresh_parts(array['boards']);
