-- 24 Dec 2026: the stream restarted at 07:47 and Twitch's stream.online / stream.offline arrived 0.2 s apart; «offline»
-- was saved last, so for 9 hours the site thought the streamer was away: no watch time, no automatic codes.
-- watch-time already sends Twitch's own answer (/streams started_at) every 5 minutes: if Twitch says live at two checks in
-- a row while the site says offline, the site goes back online. Two checks, because Twitch can list a stream for a few
-- minutes after it really ended. Never the other way: an empty answer can also be a failed request.
alter table private.stream_info add column if not exists live_unseen_since timestamptz;

create or replace function public.save_stream_info(p_title text, p_game text, p_viewers integer, p_started_at timestamptz)
returns void language plpgsql security definer set search_path to '' as $$
declare unseen timestamptz;
begin
  update private.stream_info set title = left(p_title, 200), game = left(p_game, 100), viewers = p_viewers,
    started_at = p_started_at, updated_at = now()
  where id = 1 and (title, game, viewers, started_at) is distinct from (left(p_title, 200), left(p_game, 100), p_viewers, p_started_at);

  if private.test_active() then return; end if;   -- during «Mod test» the stream is simulated
  select live_unseen_since into unseen from private.stream_info where id = 1;
  if p_started_at is null or exists (select 1 from public.timer where id = 1 and stream_online) then
    if unseen is not null then update private.stream_info set live_unseen_since = null where id = 1; end if;
  elsif unseen is null or unseen < now() - interval '15 minutes' then
    update private.stream_info set live_unseen_since = now() where id = 1;
  elsif unseen <= now() - interval '4 minutes' then
    perform public.set_stream_online(true);
    update private.stream_info set live_unseen_since = null where id = 1;
  end if;
end $$;
revoke all on function public.save_stream_info(text, text, integer, timestamptz) from public, anon, authenticated;
grant execute on function public.save_stream_info(text, text, integer, timestamptz) to service_role;
