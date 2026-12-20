-- «Arată pe stream» before the draw (owner, 20 Dec 2026: «users will get ready and will not be something
-- surprising they can miss»). The points, Discord, Legende and code raffles stayed off stream while their list
-- builds (no snow of names) and only came up at «Trage la sorți». Now a moderator can put one on stream first:
-- the OBS piece shows it solid with the reel standing still and «URMEAZĂ EXTRAGEREA» (phase 'ready') until
-- «Trage la sorți» plays the 3·2·1 and the reel. Only by that button: nothing else brings an open list up.
--   * raffles.ready_at: when it was last put on stream by hand. The code raffle starts a new list after each
--     draw, so on stream its winner counts only if drawn after ready_at (an old winner never shows as new).

alter table public.raffles add column if not exists ready_at timestamptz;

-- The guard keeps open lists off stream, except when mod_raffle_stream asks (flag for this transaction) or
-- when the raffle is already up waiting for its draw (any later save keeps it there).
create or replace function private.raffle_discord_off_stream()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
begin
  if new.rule in ('discord', 'points', 'legends', 'codes') and new.entries_closed_at is null and new.ended_at is null and new.on_stream then
    if coalesce(current_setting('icemaraton.raffle_ready', true), '') = '1' then return new; end if;
    if tg_op = 'UPDATE' and old.on_stream and old.entries_closed_at is null and old.rule = new.rule then return new; end if;
    if tg_op = 'UPDATE' and not old.on_stream and old.rule in ('discord', 'points', 'legends', 'codes') and old.entries_closed_at is null then
      raise exception 'discord_entries_open' using errcode = 'P0001';
    end if;
    new.on_stream := false;
  end if;
  return new;
end; $function$;

create or replace function public.mod_raffle_stream(p_id bigint, p_on boolean)
 returns void
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  r public.raffles%rowtype;
begin
  perform private.require_moderator();
  select * into r from public.raffles where id = p_id for update;
  if not found then raise exception 'no_raffle' using errcode = 'P0001'; end if;
  if p_on and r.ended_at is not null then raise exception 'raffle_ended' using errcode = 'P0001'; end if;
  update public.raffles set on_stream = false where on_stream and id <> p_id;
  if p_on then
    perform set_config('icemaraton.raffle_ready', '1', true);
    update public.raffles set on_stream = true, ready_at = now() where id = p_id;
    perform set_config('icemaraton.raffle_ready', '', true);
  else
    update public.raffles set on_stream = false where id = p_id;
  end if;
end; $function$;

create or replace function private.raffle_part()
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to ''
as $function$
declare
  r public.raffles%rowtype;
  d public.raffle_draws%rowtype;
  b text := (select lower(btrim(s.broadcaster_login)) from private.settings s where s.id = 1);
begin
  select * into r from public.raffles where on_stream and ended_at is null limit 1;
  if not found then return null; end if;
  -- The code raffle: only a draw made since it was put on stream (each draw starts a new list).
  select * into d from public.raffle_draws x where x.raffle_id = r.id
     and (r.rule <> 'codes' or r.ready_at is null or x.drawn_at >= r.ready_at)
   order by x.id desc limit 1;
  return jsonb_build_object(
    'id', r.id, 'prize', r.prize, 'sponsor', r.sponsor, 'rule', r.rule, 'hours', r.min_hours, 'cost', r.points_cost,
    'phase', case when d.id is not null then 'drawn'
                  when r.rule = 'codes' or (r.rule in ('points', 'discord', 'legends') and r.entries_closed_at is null) then 'ready'
                  when r.entries_closed_at is not null then 'closed' else 'open' end,
    'count', (select count(distinct coalesce(e.twitch_id, lower(e.login))) from private.raffle_eligible(r.id, r.rule, r.min_hours, r.include_mods, r.allow_past_winners, r.allow_repeat) e),
    'entries', case when r.rule in ('points', 'discord') then coalesce((select jsonb_agg(jsonb_build_object('name', x.shown, 'at', x.created_at) order by x.created_at desc) from (
        select public.public_name(e.login, e.display_name) as shown, e.created_at from public.raffle_entries e
         where e.raffle_id = r.id and lower(coalesce(e.login, '')) is distinct from b
           and (r.include_mods or not exists (select 1 from public.viewers v where v.is_moderator and (v.twitch_id = e.twitch_id or lower(v.login) = lower(e.login))))
         order by e.created_at desc limit 150) x), '[]'::jsonb) else '[]'::jsonb end,
    -- A fixed pick of 80 (by a hash of the name): the same list gives the same names every minute.
    'sample', case when r.rule not in ('points', 'discord') then coalesce((select jsonb_agg(x.shown order by x.k) from (
        select distinct e.shown, md5(r.id::text || e.shown) as k from private.raffle_eligible(r.id, r.rule, r.min_hours, r.include_mods, r.allow_past_winners, r.allow_repeat) e
         order by 2 limit 80) x), '[]'::jsonb) else '[]'::jsonb end,
    'winners', coalesce((select jsonb_agg(coalesce(x.shown_name, public.public_name(x.login, x.login)) order by x.id) from public.raffle_draws x where x.raffle_id = r.id), '[]'::jsonb),
    'draw', case when d.id is null then null else jsonb_build_object(
      'id', d.id, 'name', coalesce(d.shown_name, public.public_name(d.login, d.login)), 'at', d.drawn_at, 'shownAt', d.shown_at,
      'entrants', d.entrants, 'total', coalesce(d.entrants_total, jsonb_array_length(d.entrants))) end);
end; $function$;

-- /mod needs ready_at (the code raffle's winner on screen or not).
do $$
declare
  def text := pg_get_functiondef('public.mod_raffles()'::regprocedure);
  a text := '''on_stream'', r.on_stream,';
begin
  if (length(def) - length(replace(def, a, ''))) / length(a) <> 1 then raise exception 'mod_raffles anchor'; end if;
  execute replace(def, a, '''on_stream'', r.on_stream, ''ready_at'', r.ready_at,');
end $$;
