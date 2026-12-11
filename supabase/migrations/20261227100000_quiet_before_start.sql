-- Nothing is recorded before the start (owner, 11 Dec 2026: «clean and fresh» on 20 Dec). Until now
-- Twitch subs, resubs and gifts were recorded while the timer was 'upcoming': they added no time, but
-- filled the subs counter and Legends (49 subs between 23 Nov and 11 Dec). Now record_event() returns
-- nothing while the timer is 'upcoming', except during «Mod test». Callers already cope with no row
-- (no chat line). TipeeeStream's read position still moves on, so donations made before the start are
-- never counted later.

do $m$
declare d text;
begin
  d := pg_get_functiondef('public.record_event'::regproc);
  if position('select * into t from public.timer where id = 1 for update;' in d) = 0 then
    raise exception 'record_event: anchor not found';
  end if;
  execute replace(d, 'select * into t from public.timer where id = 1 for update;',
    'select * into t from public.timer where id = 1 for update;

  -- Before the start nothing is recorded (except during Mod test).
  if t.status = ''upcoming'' and not private.test_active() then
    return null;
  end if;');
end $m$;
