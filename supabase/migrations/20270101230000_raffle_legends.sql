-- «Tombola Legendelor» (owner, 16 Dec 2026): a fixed raffle whose list is the top 5 of each top on the site:
-- donors (€), gifted subs, bits (the Legende panels) and Top viewers (hours in chat), 20 entries in all.
-- The list follows the tops live until the draw; someone in two tops has two chances. Streamer never on it,
-- moderators only with «Intră și moderatorii» (then the next one in that top takes the place). Hidden names
-- («Anonim») are skipped, like on the site. Like the points raffles it is not on stream while the list builds;
-- «Trage la sorți» puts it on stream. Prize: HyperX SoloCast 2 Pro + Cloud Stinger 3 Wireless (HyperX).
-- The owner chose this list knowingly: three of the four tops are paid (16 Dec 2026).

alter table public.raffles drop constraint raffles_rule_check;
alter table public.raffles add constraint raffles_rule_check
  check (rule = any (array['all', 'subs', 'hours', 'points', 'discord', 'legends']));

create or replace function private.raffle_rule_ok(p_rule text, p_min_hours numeric)
returns void language plpgsql immutable set search_path to '' as $function$
begin
  if p_rule not in ('all', 'subs', 'hours', 'points', 'discord', 'legends') then raise exception 'bad_raffle' using errcode = 'P0001'; end if;
  if p_rule = 'hours' and (p_min_hours is null or p_min_hours <= 0 or p_min_hours > 2000) then
    raise exception 'bad_raffle_hours' using errcode = 'P0001';
  end if;
end; $function$;

-- One row per place: cat = donated | gifts | bits | hours.
create or replace function private.legends_pool(p_mods boolean)
returns table(twitch_id text, login text, shown text, cat text)
language sql stable security definer set search_path to '' as $function$
  with b as (select lower(btrim(s.broadcaster_login)) as l from private.settings s where s.id = 1),
  sup as (
    select s.key, s.last_at, s.donated, s.gifts::numeric as gifts, s.bits::numeric as bits,
           coalesce(v.twitch_id, (select w.twitch_id from public.watch_time w where lower(w.login) = s.key limit 1)) as twitch_id,
           coalesce(v.login, s.user_login, s.user_name) as login,
           public.public_name(s.user_login, s.user_name) as shown,
           coalesce(v.is_moderator, false) as is_mod
      from private.supporter_totals s
      left join lateral (select x.twitch_id, x.login, x.is_moderator from public.viewers x
                          where x.login is not null and (lower(x.login) = s.key or lower(x.display_name) = s.key)
                          order by lower(x.login) = s.key desc limit 1) v on true
     where s.key is distinct from (select l from b)),
  ranked as (
    select c.cat, x.twitch_id, x.login, x.shown,
           row_number() over (partition by c.cat order by c.val desc, x.last_at, x.key) as rn
      from sup x
      cross join lateral (values ('donated', x.donated), ('gifts', x.gifts), ('bits', x.bits)) c(cat, val)
     where c.val > 0 and x.shown <> 'Anonim' and (p_mods or not x.is_mod)),
  watch as (
    select y.twitch_id, y.login, y.shown, row_number() over (order by y.minutes desc, y.twitch_id) as rn
      from (select w.twitch_id, w.login, w.minutes, public.public_name(w.login, w.display_name) as shown
              from public.watch_time w where w.minutes >= 60 order by w.minutes desc limit 60) y
     where y.shown <> 'Anonim' and lower(coalesce(y.login, '')) is distinct from (select l from b)
       and (p_mods or not exists (select 1 from public.viewers v where v.is_moderator and (v.twitch_id = y.twitch_id or lower(v.login) = lower(y.login)))))
  select twitch_id, login, shown, cat from ranked where rn <= 5
  union all
  select twitch_id, login, shown, 'hours' from watch where rn <= 5;
$function$;
revoke execute on function private.legends_pool(boolean) from public, anon, authenticated;

create or replace function private.raffle_pool(p_rule text, p_min_hours numeric, p_mods boolean)
returns table(twitch_id text, login text, shown text)
language sql stable security definer set search_path to '' as $function$
  with b as (select lower(btrim(s.broadcaster_login)) as l from private.settings s where s.id = 1)
  select v.twitch_id, coalesce(v.display_name, v.login), public.public_name(v.login, v.display_name)
    from public.viewers v
    where p_rule in ('all', 'subs') and v.login is not null and (p_mods or not v.is_moderator)
      and lower(v.login) is distinct from (select l from b)
      and (p_rule = 'all' or v.is_subscriber)
  union all
  select w.twitch_id, coalesce(w.display_name, w.login), public.public_name(w.login, w.display_name)
    from public.watch_time w
    where p_rule = 'hours' and w.minutes >= ceil(coalesce(p_min_hours, 1) * 60)
      and lower(w.login) is distinct from (select l from b)
      and (p_mods or not exists (select 1 from public.viewers v where v.is_moderator and (v.twitch_id = w.twitch_id or lower(v.login) = lower(w.login))))
  union all
  select l.twitch_id, l.login, l.shown from private.legends_pool(p_mods) l where p_rule = 'legends';
$function$;

-- Off stream while the list builds, on stream at the draw (like the points raffles).
do $$
declare
  def text;
  a text;
begin
  def := pg_get_functiondef('private.on_raffle_points_draw()'::regprocedure);
  a := 'is distinct from ''points'' then return new;';
  if (length(def) - length(replace(def, a, ''))) / length(a) <> 1 then raise exception 'on_raffle_points_draw anchor'; end if;
  execute replace(def, a, 'not in (''points'', ''legends'') then return new;');

  def := pg_get_functiondef('private.raffle_discord_off_stream()'::regprocedure);
  a := 'in (''discord'', ''points'')';
  if (length(def) - length(replace(def, a, ''))) / length(a) <> 2 then raise exception 'raffle_discord_off_stream anchor'; end if;
  execute replace(def, a, 'in (''discord'', ''points'', ''legends'')');
end $$;

-- /mod «Înscrieri»: each person's places in the tops (leg, cats).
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
    who as (select k from ent union select k from tik union select k from man union select k from leg)
    select coalesce(jsonb_agg(jsonb_build_object(
             'key', w.k, 'name', coalesce(e.dn, t.dn, m.dn, g.dn, e.login, t.login, m.login, g.login), 'login', coalesce(e.login, t.login, m.login, g.login),
             'tw', coalesce(e.n, 0), 'wheel', coalesce(t.n, 0), 'ext', coalesce(m.n, 0), 'leg', coalesce(g.n, 0), 'cats', coalesce(g.cats, '[]'::jsonb),
             'rows', coalesce(m.rows, '[]'::jsonb),
             'total', coalesce(e.n, 0) + coalesce(t.n, 0) + coalesce(m.n, 0) + coalesce(g.n, 0))
           order by coalesce(e.n, 0) + coalesce(t.n, 0) + coalesce(m.n, 0) + coalesce(g.n, 0) desc,
                    lower(coalesce(e.dn, t.dn, m.dn, g.dn, e.login, t.login, m.login, g.login))), '[]'::jsonb)
      from who w left join ent e on e.k = w.k left join tik t on t.k = w.k left join man m on m.k = w.k left join leg g on g.k = w.k);
end; $function$;

-- The site's Tombole card: the viewer's own places in the tops.
create or replace function public.my_raffles()
returns jsonb language plpgsql stable security definer set search_path to '' as $function$
declare
  v public.viewers%rowtype;
begin
  select * into v from public.viewers where id = (select auth.uid());
  if not found then return '[]'::jsonb; end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', r.id, 'tw', m.tw, 'wheel', m.wheel, 'ext', m.ext, 'leg', jsonb_array_length(m.cats), 'cats', m.cats,
             'can', m.tw + m.wheel + m.ext + jsonb_array_length(m.cats) = 0 or exists (
                      select 1 from private.raffle_eligible(r.id, r.rule, r.min_hours, r.include_mods, r.allow_past_winners, r.allow_repeat) q
                       where q.can_win and (q.twitch_id = v.twitch_id or lower(q.login) in (lower(v.login), lower(v.display_name)))),
             'won', exists (select 1 from public.raffle_draws d where d.raffle_id = r.id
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
               else '[]'::jsonb end as cats) m
     where r.ended_at is null
       and (r.rule in ('points', 'discord') or r.pinned is not null
            or exists (select 1 from public.raffle_manual x where x.raffle_id = r.id)
            or exists (select 1 from public.raffle_tickets t where t.raffle_id = r.id))
  );
end; $function$;

insert into public.raffles (prize, sponsor, rule, pinned, include_mods, allow_past_winners, allow_repeat, on_stream)
select 'Microfon HyperX SoloCast 2 Pro + Căști HyperX Cloud Stinger 3 Wireless', 'HyperX', 'legends', 'fixed', false, true, false, false
 where not exists (select 1 from public.raffles where rule = 'legends' and ended_at is null);

delete from private.public_cache where key = 'raffle_lists';
