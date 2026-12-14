-- Fixed raffles + wheel tickets (owner, 14 Dec 2026).
-- 1. A channel-points raffle can be saved without a cost: it waits on /mod and goes on Twitch as
--    soon as a moderator writes the cost («custom in the dashboard»).
-- 2. A wheel slice can be a ticket for a channel-points raffle: landing on it gives that person one
--    more chance in the raffle, merged with their channel-points entry (each ticket = +1 chance).
--    A ticket isn't a prize to give (not in «De dat»). While the raffle's entries are closed its
--    slices don't come up on the wheel; if the raffle is deleted they get chance 0. Draws stay free:
--    tickets come from watch time, never money.

-- 1. Cost later.
do $$
declare d text := pg_get_functiondef('public.mod_raffle_save(bigint,text,text,text,numeric,boolean,boolean,boolean,integer,text)'::regprocedure);
        a text := $a$if p_rule = 'points' and (cost is null or cost not between 1 and 1000000) then$a$;
        b text := $b$if r.rule = 'points' and p_rule <> 'points' then
    if exists (select 1 from public.raffle_entries e where e.raffle_id = p_id) then raise exception 'raffle_has_entries' using errcode = 'P0001'; end if;$b$;
begin
  if position(a in d) = 0 or position(b in d) = 0 then raise exception 'mod_raffle_save anchor missing'; end if;
  d := replace(d, a, $x$if p_rule = 'points' and cost is not null and cost not between 1 and 1000000 then$x$);
  d := replace(d, b, $x$if r.rule = 'points' and p_rule <> 'points' then
    if exists (select 1 from public.raffle_entries e where e.raffle_id = p_id)
       or exists (select 1 from public.raffle_tickets t where t.raffle_id = p_id) then raise exception 'raffle_has_entries' using errcode = 'P0001'; end if;
    update public.prizes set raffle_id = null, weight = 0 where raffle_id = p_id;$x$);
  execute d;
end $$;

create or replace function public.raffle_reward_plan()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  ids bigint[];
begin
  -- Claim the rewards to create (30 s), so two moderators clicking at once don't make two.
  -- No cost yet: the raffle waits on /mod.
  ids := array(select id from public.raffles
               where rule = 'points' and points_cost is not null and entries_closed_at is null and twitch_reward_id is null
                 and (reward_creating_at is null or reward_creating_at < now() - interval '30 seconds'));
  update public.raffles set reward_creating_at = now() where id = any (ids);
  return jsonb_build_object(
    'test', private.test_active(),
    'create', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'prize', prize, 'cost', points_cost)) from public.raffles where id = any (ids)), '[]'::jsonb),
    'delete', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'reward', twitch_reward_id)) from public.raffles
                        where twitch_reward_id is not null and entries_closed_at is not null), '[]'::jsonb),
    'trash', coalesce((select jsonb_agg(reward_id) from private.raffle_reward_trash where removed_at is null), '[]'::jsonb));
end; $$;

-- 2. Wheel tickets.
alter table public.prizes add column raffle_id bigint references public.raffles(id) on delete set null;
alter table public.spins add column raffle_id bigint references public.raffles(id) on delete set null;

create table public.raffle_tickets (
  id           bigserial primary key,
  raffle_id    bigint not null references public.raffles(id) on delete cascade,
  spin_id      bigint unique references public.spins(id) on delete cascade,
  twitch_id    text not null,
  login        text,
  display_name text,
  created_at   timestamptz not null default now()
);
create index raffle_tickets_raffle on public.raffle_tickets (raffle_id);
alter table public.raffle_tickets enable row level security;
revoke all on public.raffle_tickets from anon, authenticated;
create trigger state_raffle_t after insert or delete or update on public.raffle_tickets
  for each statement execute function private.on_state_change('raffle');

-- A deleted raffle's ticket slices stop coming up (chance 0) instead of turning into a plain prize.
create or replace function private.raffle_gone_slices()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  update public.prizes set weight = 0 where raffle_id = old.id;
  return old;
end; $$;
create trigger raffle_gone_slices before delete on public.raffles
  for each row execute function private.raffle_gone_slices();

-- The wheel: 2–16 slices; a slice may be a ticket for an open channel-points raffle.
create or replace function public.mod_set_prizes(p_prizes jsonb)
 returns void
 language plpgsql security definer set search_path to ''
as $function$
declare
  x jsonb;
  pos integer := 0;
  n integer;
begin
  perform private.require_moderator();
  if jsonb_typeof(p_prizes) is distinct from 'array' or jsonb_array_length(p_prizes) not between 2 and 16 then
    raise exception 'need_2_16' using errcode = 'P0001';
  end if;
  n := jsonb_array_length(p_prizes);
  if exists (select 1 from jsonb_array_elements(p_prizes) e
             where jsonb_typeof(e) <> 'object'
                or length(btrim(coalesce(e ->> 'short_label', ''))) not between 1 and 16
                or length(btrim(coalesce(e ->> 'full_label', ''))) not between 1 and 80
                or coalesce(e ->> 'weight', '1') !~ '^[0-9]{1,4}$'
                or coalesce(e ->> 'is_win', 'true') not in ('true', 'false')
                or coalesce(e ->> 'raffle_id', '') !~ '^[0-9]{0,18}$') then
    raise exception 'bad_prizes' using errcode = 'P0001';
  end if;
  if exists (select 1 from jsonb_array_elements(p_prizes) e
             where nullif(e ->> 'raffle_id', '') is not null
               and not exists (select 1 from public.raffles r where r.id = (e ->> 'raffle_id')::bigint and r.rule = 'points' and r.ended_at is null)) then
    raise exception 'bad_ticket_raffle' using errcode = 'P0001';
  end if;
  if not exists (select 1 from jsonb_array_elements(p_prizes) e where coalesce(e ->> 'weight', '1')::integer > 0) then
    raise exception 'no_prizes' using errcode = 'P0001';
  end if;
  delete from public.prizes where position >= n;
  for x in select * from jsonb_array_elements(p_prizes) loop
    insert into public.prizes (position, short_label, full_label, win_label, sponsor, is_win, weight, raffle_id)
      values (pos, btrim(x ->> 'short_label'), btrim(x ->> 'full_label'),
              coalesce(nullif(btrim(coalesce(x ->> 'win_label', '')), ''), btrim(x ->> 'full_label')),
              left(nullif(btrim(coalesce(x ->> 'sponsor', '')), ''), 60),
              coalesce((x ->> 'is_win')::boolean, true), coalesce((x ->> 'weight')::integer, 1),
              nullif(x ->> 'raffle_id', '')::bigint)
    on conflict (position) do update set
      short_label = excluded.short_label, full_label = excluded.full_label, win_label = excluded.win_label,
      sponsor = excluded.sponsor, is_win = excluded.is_win, weight = excluded.weight, raffle_id = excluded.raffle_id;
    pos := pos + 1;
  end loop;
end; $function$;

-- A spin on a ticket slice: the ticket goes into the raffle; the slice of a closed raffle doesn't come up.
do $$
declare d text := pg_get_functiondef('public.spin()'::regprocedure);
        w text := 'from public.prizes where weight > 0';
        a text := $a$insert into public.spins (twitch_id, user_login, prize_position, bonus, prize_label, prize_sponsor, prize_is_win)
    values (me.twitch_id, coalesce(me.login, me.display_name, me.twitch_id), p.position, use_bonus, p.win_label, p.sponsor, p.is_win)
    returning id into new_id;$a$;
begin
  if position(a in d) = 0 or (length(d) - length(replace(d, w, ''))) / length(w) <> 2 then raise exception 'spin anchor missing'; end if;
  d := replace(d, w, $x$from public.prizes where weight > 0
      and (prizes.raffle_id is null or exists (select 1 from public.raffles r where r.id = prizes.raffle_id
                                                and r.entries_closed_at is null and r.ended_at is null))$x$);
  d := replace(d, a, $x$insert into public.spins (twitch_id, user_login, prize_position, bonus, prize_label, prize_sponsor, prize_is_win, raffle_id)
    values (me.twitch_id, coalesce(me.login, me.display_name, me.twitch_id), p.position, use_bonus, p.win_label, p.sponsor,
            p.is_win and p.raffle_id is null, p.raffle_id)
    returning id into new_id;
  if p.raffle_id is not null then
    insert into public.raffle_tickets (raffle_id, spin_id, twitch_id, login, display_name)
      values (p.raffle_id, new_id, me.twitch_id, me.login, me.display_name);
  end if;$x$);
  execute d;
end $$;

-- Who is on a raffle's list: now with the wheel tickets (one row per ticket, same person as their points entry).
create or replace function private.raffle_eligible(p_raffle bigint, p_rule text, p_min_hours numeric, p_mods boolean, p_past boolean, p_repeat boolean)
 returns table(twitch_id text, login text, shown text, can_win boolean)
 language sql
 stable security definer
 set search_path to ''
as $function$
  with b as (select lower(btrim(s.broadcaster_login)) as l from private.settings s where s.id = 1),
  base as (
    select p.twitch_id, p.login, p.shown from private.raffle_pool(p_rule, p_min_hours, p_mods) p where p_rule not in ('points', 'discord')
    union all
    select e.twitch_id, coalesce(e.display_name, e.login), public.public_name(e.login, e.display_name)
      from public.raffle_entries e
      where p_rule in ('points', 'discord') and e.raffle_id = p_raffle
        and lower(coalesce(e.login, '')) is distinct from (select l from b)
        and (p_mods or not exists (select 1 from public.viewers v where v.is_moderator and (v.twitch_id = e.twitch_id or lower(v.login) = lower(e.login))))
    union all
    select t.twitch_id, coalesce(t.display_name, t.login), public.public_name(t.login, t.display_name)
      from public.raffle_tickets t
      where t.raffle_id = p_raffle
        and lower(coalesce(t.login, '')) is distinct from (select l from b)
        and (p_mods or not exists (select 1 from public.viewers v where v.is_moderator and v.twitch_id = t.twitch_id))
    union all
    select v.twitch_id, coalesce(v.display_name, v.login, m.name), public.public_name(coalesce(v.login, m.name), coalesce(v.display_name, m.name))
      from public.raffle_manual m
      cross join lateral generate_series(1, m.chances) g
      -- Who the name is: a viewer of the site first, else the raffle's own Twitch/Discord entrant.
      left join lateral (select y.twitch_id, y.login, y.display_name, y.is_moderator from (
                           select x.twitch_id, x.login, x.display_name, x.is_moderator, 0 as o, lower(x.login) = lower(m.name) as exact
                             from public.viewers x
                            where x.login is not null and (lower(x.login) = lower(m.name) or lower(x.display_name) = lower(m.name))
                           union all
                           select x.twitch_id, x.login, x.display_name, false, 1, lower(x.login) = lower(m.name)
                             from public.raffle_entries x
                            where x.raffle_id = m.raffle_id and x.login is not null
                              and (lower(x.login) = lower(m.name) or lower(x.display_name) = lower(m.name))) y
                          order by y.o, y.exact desc limit 1) v on true
      where m.raffle_id = p_raffle
        and lower(m.name) is distinct from (select l from b)
        and lower(coalesce(v.login, '')) is distinct from (select l from b)
        and (p_mods or not coalesce(v.is_moderator, false))
  )
  select p.twitch_id, p.login, p.shown,
         (p_repeat or not exists (select 1 from public.raffle_draws d where d.raffle_id = p_raffle
                                  and (d.twitch_id = p.twitch_id or (d.twitch_id is null and lower(d.login) = lower(p.login)))))
     and (p_past or not exists (select 1 from public.raffle_draws d where d.raffle_id is distinct from p_raffle
                                and (d.twitch_id = p.twitch_id or (d.twitch_id is null and lower(d.login) = lower(p.login)))))
    from base p;
$function$;

-- /mod: how many wheel tickets each raffle has.
do $$
declare d text := pg_get_functiondef('public.mod_raffles()'::regprocedure);
        a text := $a$'entries', (select count(*) from public.raffle_entries e where e.raffle_id = r.id),$a$;
begin
  if position(a in d) = 0 then raise exception 'mod_raffles anchor missing'; end if;
  execute replace(d, a, a || $x$
      'tickets', (select count(*) from public.raffle_tickets t where t.raffle_id = r.id),$x$);
end $$;
