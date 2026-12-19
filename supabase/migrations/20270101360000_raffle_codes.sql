-- «5000 puncte ASUS ROG» (owner, 19 Dec 2026): the ASUS secret codes («puncte» codes, ASUS ROG for now)
-- make a raffle list on /mod and the streamer draws a winner from it every day.
--   * New raffle rule 'codes': one chance per «puncte» code claimed (code_claims) whose sponsor is the raffle's
--     sponsor, counted since this raffle's last draw (owner: «since the last draw»; a late or skipped day just
--     carries on). The draw saves the full list in the proof log as for every raffle.
--   * The same person can win again on a later day (allow_repeat on); past winners of other raffles are in.
--   * One fixed raffle (pinned 'fixed'): never deleted, never needs closing; «Trage la sorți» once a day.
--     Off stream while the list builds, on stream at the draw (like the points and Legende raffles).
--   * The site's Tombole card stays «open» and shows the viewer's own codes since the last draw.

alter table public.raffles drop constraint raffles_rule_check;
alter table public.raffles add constraint raffles_rule_check
  check (rule = any (array['all', 'subs', 'hours', 'points', 'discord', 'legends', 'codes']));

create or replace function private.raffle_rule_ok(p_rule text, p_min_hours numeric)
returns void language plpgsql immutable set search_path to '' as $function$
begin
  if p_rule not in ('all', 'subs', 'hours', 'points', 'discord', 'legends', 'codes') then raise exception 'bad_raffle' using errcode = 'P0001'; end if;
  if p_rule = 'hours' and (p_min_hours is null or p_min_hours <= 0 or p_min_hours > 2000) then
    raise exception 'bad_raffle_hours' using errcode = 'P0001';
  end if;
end; $function$;

-- One row per claim: «puncte» codes of the raffle's sponsor, claimed after the raffle's last draw.
create or replace function private.code_pool(p_raffle bigint, p_mods boolean)
returns table(twitch_id text, login text, shown text, claimed_at timestamptz)
language sql stable security definer set search_path to '' as $function$
  with r as (select x.id, lower(btrim(coalesce(x.sponsor, ''))) as sp,
                    coalesce((select max(d.drawn_at) from public.raffle_draws d where d.raffle_id = x.id), '-infinity'::timestamptz) as since
               from public.raffles x where x.id = p_raffle and x.rule = 'codes'),
       b as (select lower(btrim(s.broadcaster_login)) as l from private.settings s where s.id = 1)
  select v.twitch_id, coalesce(v.display_name, v.login), public.public_name(v.login, v.display_name), k.claimed_at
    from r
    join public.secret_codes c on c.kind = 'points' and lower(btrim(coalesce(c.sponsor, ''))) = r.sp
    join public.code_claims k on k.code_id = c.id and k.claimed_at > r.since
    join public.viewers v on v.id = k.viewer_id
   where lower(coalesce(v.login, '')) is distinct from (select l from b)
     and (p_mods or not v.is_moderator);
$function$;
revoke execute on function private.code_pool(bigint, boolean) from public, anon, authenticated;

-- The draw list (raffle_eligible) gets the codes; /mod, the site and the OBS piece all read it from there.
do $$
declare
  def text;
  a text;
begin
  def := pg_get_functiondef('private.raffle_eligible(bigint, text, numeric, boolean, boolean, boolean)'::regprocedure);
  a := 'from private.raffle_pool(p_rule, p_min_hours, p_mods) p where p_rule not in (''points'', ''discord'')';
  if (length(def) - length(replace(def, a, ''))) / length(a) <> 1 then raise exception 'raffle_eligible anchor'; end if;
  execute replace(def, a, a || E'\n    union all\n    select c.twitch_id, c.login, c.shown from private.code_pool(p_raffle, p_mods) c where p_rule = ''codes''');

  def := pg_get_functiondef('private.on_raffle_points_draw()'::regprocedure);
  a := 'not in (''points'', ''legends'') then return new;';
  if (length(def) - length(replace(def, a, ''))) / length(a) <> 1 then raise exception 'on_raffle_points_draw anchor'; end if;
  execute replace(def, a, 'not in (''points'', ''legends'', ''codes'') then return new;');

  def := pg_get_functiondef('private.raffle_discord_off_stream()'::regprocedure);
  a := 'in (''discord'', ''points'', ''legends'')';
  if (length(def) - length(replace(def, a, ''))) / length(a) <> 2 then raise exception 'raffle_discord_off_stream anchor'; end if;
  execute replace(def, a, 'in (''discord'', ''points'', ''legends'', ''codes'')');

  -- The site: a codes raffle is always taking entries (each draw starts a new list).
  def := pg_get_functiondef('private.raffle_lists_build()'::regprocedure);
  a := '''open'', r.entries_closed_at is null,';
  if (length(def) - length(replace(def, a, ''))) / length(a) <> 1 then raise exception 'raffle_lists_build anchor'; end if;
  execute replace(def, a, '''open'', r.entries_closed_at is null or r.rule = ''codes'',');
end $$;

-- /mod «Înscrieri»: each person's codes since the last draw.
create or replace function public.mod_raffle_people(p_id bigint)
returns jsonb language plpgsql stable security definer set search_path to '' as $function$
begin
  perform private.require_moderator();
  return (
    with ent as (
      select e.twitch_id as k, max(e.login) as login, max(e.display_name) as dn, count(*)::int as n
        from public.raffle_entries e where e.raffle_id = p_id group by e.twitch_id),
    tik as (
      select t.twitch_id as k, max(t.login) as login, max(t.display_name) as dn, count(*)::int as n
        from public.raffle_tickets t where t.raffle_id = p_id group by t.twitch_id),
    man as (
      select coalesce(v.twitch_id, 'n:' || lower(m.name)) as k, max(coalesce(v.login, m.name)) as login,
             max(coalesce(v.display_name, m.name)) as dn, sum(m.chances)::int as n, jsonb_agg(m.id order by m.id desc) as rows
        from public.raffle_manual m
        left join lateral (select y.twitch_id, y.login, y.display_name from (
                             select x.twitch_id, x.login, x.display_name, 0 as o, lower(x.login) = lower(m.name) as exact
                               from public.viewers x
                              where x.login is not null and (lower(x.login) = lower(m.name) or lower(x.display_name) = lower(m.name))
                             union all
                             select x.twitch_id, x.login, x.display_name, 1, lower(x.login) = lower(m.name)
                               from public.raffle_entries x
                              where x.raffle_id = m.raffle_id and x.login is not null
                                and (lower(x.login) = lower(m.name) or lower(x.display_name) = lower(m.name))) y
                            order by y.o, y.exact desc limit 1) v on true
       where m.raffle_id = p_id
       group by 1),
    leg as (
      select coalesce(l.twitch_id, 'n:' || lower(l.login)) as k, max(l.login) as login, max(l.shown) as dn, count(*)::int as n,
             jsonb_agg(l.cat order by array_position(array['donated', 'gifts', 'bits', 'hours'], l.cat)) as cats
        from public.raffles r cross join lateral private.legends_pool(r.include_mods) l
       where r.id = p_id and r.rule = 'legends'
       group by 1),
    cod as (
      select c.twitch_id as k, max(c.login) as login, max(c.login) as dn, count(*)::int as n
        from public.raffles r cross join lateral private.code_pool(r.id, r.include_mods) c
       where r.id = p_id and r.rule = 'codes'
       group by 1),
    who as (select k from ent union select k from tik union select k from man union select k from leg union select k from cod)
    select coalesce(jsonb_agg(jsonb_build_object(
             'key', w.k, 'name', coalesce(e.dn, t.dn, m.dn, g.dn, c.dn, e.login, t.login, m.login, g.login, c.login),
             'login', coalesce(e.login, t.login, m.login, g.login, c.login),
             'tw', coalesce(e.n, 0), 'wheel', coalesce(t.n, 0), 'ext', coalesce(m.n, 0), 'leg', coalesce(g.n, 0), 'cats', coalesce(g.cats, '[]'::jsonb),
             'codes', coalesce(c.n, 0), 'rows', coalesce(m.rows, '[]'::jsonb),
             'total', coalesce(e.n, 0) + coalesce(t.n, 0) + coalesce(m.n, 0) + coalesce(g.n, 0) + coalesce(c.n, 0))
           order by coalesce(e.n, 0) + coalesce(t.n, 0) + coalesce(m.n, 0) + coalesce(g.n, 0) + coalesce(c.n, 0) desc,
                    lower(coalesce(e.dn, t.dn, m.dn, g.dn, c.dn, e.login, t.login, m.login, g.login, c.login))), '[]'::jsonb)
      from who w left join ent e on e.k = w.k left join tik t on t.k = w.k left join man m on m.k = w.k
                 left join leg g on g.k = w.k left join cod c on c.k = w.k);
end; $function$;

-- The site's Tombole card: the viewer's own codes since the last draw. A daily raffle never shows «Ai câștigat»
-- (the winners line names the last winner; the viewer keeps seeing today's chances).
create or replace function public.my_raffles()
returns jsonb language plpgsql stable security definer set search_path to '' as $function$
declare
  v public.viewers%rowtype;
begin
  select * into v from public.viewers where id = (select auth.uid());
  if not found then return '[]'::jsonb; end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', r.id, 'tw', m.tw, 'wheel', m.wheel, 'ext', m.ext, 'leg', jsonb_array_length(m.cats), 'cats', m.cats, 'codes', m.codes,
             'can', m.tw + m.wheel + m.ext + jsonb_array_length(m.cats) + m.codes = 0 or exists (
                      select 1 from private.raffle_eligible(r.id, r.rule, r.min_hours, r.include_mods, r.allow_past_winners, r.allow_repeat) q
                       where q.can_win and (q.twitch_id = v.twitch_id or lower(q.login) in (lower(v.login), lower(v.display_name)))),
             'won', r.rule <> 'codes' and exists (select 1 from public.raffle_draws d where d.raffle_id = r.id
                             and (d.twitch_id = v.twitch_id or lower(d.login) = lower(v.login))))), '[]'::jsonb)
      from public.raffles r
      cross join lateral (
        select (select count(*) from public.raffle_entries e
                 where e.raffle_id = r.id
                   and (e.twitch_id = v.twitch_id or (e.twitch_id like 'discord:%' and lower(e.login) = lower(v.login))))::int as tw,
               (select count(*) from public.raffle_tickets t where t.raffle_id = r.id and t.twitch_id = v.twitch_id)::int as wheel,
               coalesce((select sum(x.chances) from public.raffle_manual x
                          where x.raffle_id = r.id and lower(x.name) in (lower(v.login), lower(v.display_name))), 0)::int as ext,
               case when r.rule = 'legends' then
                 (select coalesce(jsonb_agg(l.cat order by array_position(array['donated', 'gifts', 'bits', 'hours'], l.cat)), '[]'::jsonb)
                    from private.legends_pool(r.include_mods) l
                   where l.twitch_id = v.twitch_id or lower(l.login) in (lower(v.login), lower(v.display_name)))
               else '[]'::jsonb end as cats,
               case when r.rule = 'codes' then
                 (select count(*) from private.code_pool(r.id, r.include_mods) c where c.twitch_id = v.twitch_id)::int
               else 0 end as codes) m
     where r.ended_at is null
       and (r.rule in ('points', 'discord') or r.pinned is not null
            or exists (select 1 from public.raffle_manual x where x.raffle_id = r.id)
            or exists (select 1 from public.raffle_tickets t where t.raffle_id = r.id))
  );
end; $function$;

-- The fixed daily raffle. Moderators in (owner's default since 19 Dec 2026), repeat winners allowed.
insert into public.raffles (prize, sponsor, rule, pinned, include_mods, allow_past_winners, allow_repeat, on_stream)
select '5000 puncte ASUS ROG', 'ASUS ROG', 'codes', 'fixed', true, true, true, false
 where not exists (select 1 from public.raffles where rule = 'codes' and ended_at is null);

delete from private.public_cache where key = 'raffle_lists';
