-- Manual raffle entries (owner, 11 Dec 2026): moderators add names from outside the site (other
-- platforms, giveaways run elsewhere) to any raffle. Each chance is one more row in the draw: the same
-- person can have many, and they add to a Twitch or Discord entry of the same person («count both»).
-- Editable until the first draw. A name that matches a viewer (login or display name) is that viewer:
-- same moderator / streamer / past-winner rules, and the site shows them «Ai câștigat la tombolă».

create table public.raffle_manual (
  id        bigserial primary key,
  raffle_id bigint not null references public.raffles(id) on delete cascade,
  name      text not null check (char_length(name) between 1 and 40),
  chances   integer not null default 1 check (chances between 1 and 1000),
  source    text check (source is null or char_length(source) <= 40),
  added_by  text,
  added_at  timestamptz not null default now()
);
create index raffle_manual_raffle on public.raffle_manual (raffle_id);
alter table public.raffle_manual enable row level security;
revoke all on public.raffle_manual from anon, authenticated;
revoke all on sequence public.raffle_manual_id_seq from anon, authenticated;

-- Everyone who can be drawn, one row per chance.
create or replace function private.raffle_eligible(p_raffle bigint, p_rule text, p_min_hours numeric, p_mods boolean, p_past boolean, p_repeat boolean)
 returns table(twitch_id text, login text, shown text, can_win boolean)
 language sql stable security definer set search_path to ''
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

-- The draw: a random row, so more chances = more likely. The reel and the total count people, not chances.
create or replace function public.mod_raffle_draw(p_id bigint)
 returns text
 language plpgsql security definer set search_path to ''
as $function$
declare
  r public.raffles%rowtype;
  full_list jsonb;
  w jsonb;
  pool jsonb;
begin
  perform private.require_moderator();
  select * into r from public.raffles where id = p_id for update;
  if not found then raise exception 'no_raffle' using errcode = 'P0001'; end if;
  if r.ended_at is not null then raise exception 'raffle_ended' using errcode = 'P0001'; end if;
  if r.entries_closed_at is null then
    update public.raffles set entries_closed_at = now() where id = r.id;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('tid', e.twitch_id, 'login', e.login, 'shown', e.shown, 'ok', e.can_win)), '[]'::jsonb)
    into full_list from private.raffle_eligible(r.id, r.rule, r.min_hours, r.include_mods, r.allow_past_winners, r.allow_repeat) e;
  select e into w from jsonb_array_elements(full_list) e where (e ->> 'ok')::boolean order by random() limit 1;
  if w is null then raise exception 'raffle_empty' using errcode = 'P0001'; end if;
  select coalesce(jsonb_agg(shown order by random()), '[]'::jsonb) into pool from (
    (select z.shown from (select distinct on (coalesce(e ->> 'tid', lower(e ->> 'login'))) e ->> 'shown' as shown
                            from jsonb_array_elements(full_list) e
                           where coalesce(e ->> 'tid', lower(e ->> 'login')) is distinct from coalesce(w ->> 'tid', lower(w ->> 'login'))
                           order by coalesce(e ->> 'tid', lower(e ->> 'login'))) z
      order by random() limit 299)
    union all select w ->> 'shown') x;
  insert into public.raffle_draws (raffle_id, twitch_id, login, shown_name, entrants, entrants_total, drawn_by)
    values (r.id, w ->> 'tid', w ->> 'login', w ->> 'shown', pool,
            (select count(distinct coalesce(e ->> 'tid', lower(e ->> 'login'))) from jsonb_array_elements(full_list) e),
            private.me_login());
  perform private.alert('raffle', format('Tombolă: %s a câștigat «%s»%s. Marcați «Dat» pe /mod după ce primește premiul.',
    w ->> 'login', r.prize, case when r.sponsor is not null then ' (de la ' || r.sponsor || ')' else '' end));
  return w ->> 'login';
end; $function$;

-- Add: p_rows = [{name, n}], p_source optional (shown on /mod only).
create or replace function public.mod_raffle_manual_add(p_id bigint, p_rows jsonb, p_source text default null)
 returns integer
 language plpgsql security definer set search_path to ''
as $function$
declare
  r public.raffles%rowtype;
  src text := nullif(btrim(coalesce(p_source, '')), '');
  added integer;
begin
  perform private.require_moderator();
  select * into r from public.raffles where id = p_id for update;
  if not found then raise exception 'no_raffle' using errcode = 'P0001'; end if;
  if r.ended_at is not null then raise exception 'raffle_ended' using errcode = 'P0001'; end if;
  if exists (select 1 from public.raffle_draws d where d.raffle_id = p_id) then raise exception 'raffle_drawn' using errcode = 'P0001'; end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) not between 1 and 2000
     or (src is not null and char_length(src) > 40)
     or exists (select 1 from jsonb_array_elements(p_rows) e
                 where jsonb_typeof(e) <> 'object' or jsonb_typeof(e -> 'name') is distinct from 'string'
                    or char_length(btrim(e ->> 'name')) not between 1 and 40
                    or not (case when coalesce(e ->> 'n', '1') ~ '^[0-9]{1,4}$' then coalesce(e ->> 'n', '1')::int between 1 and 1000 else false end)) then
    raise exception 'bad_manual' using errcode = 'P0001';
  end if;
  insert into public.raffle_manual (raffle_id, name, chances, source, added_by)
    select p_id, btrim(e ->> 'name'), coalesce(e ->> 'n', '1')::int, src, private.me_login()
      from jsonb_array_elements(p_rows) e;
  if (select sum(m.chances) from public.raffle_manual m where m.raffle_id = p_id) > 20000 then
    raise exception 'manual_too_many' using errcode = 'P0001';
  end if;
  select coalesce(sum(coalesce(e ->> 'n', '1')::int), 0) into added from jsonb_array_elements(p_rows) e;
  return added;
end; $function$;

-- Remove one added line, or all of them (p_row null).
create or replace function public.mod_raffle_manual_del(p_id bigint, p_row bigint default null)
 returns void
 language plpgsql security definer set search_path to ''
as $function$
declare
  r public.raffles%rowtype;
begin
  perform private.require_moderator();
  select * into r from public.raffles where id = p_id for update;
  if not found then raise exception 'no_raffle' using errcode = 'P0001'; end if;
  if r.ended_at is not null then raise exception 'raffle_ended' using errcode = 'P0001'; end if;
  if exists (select 1 from public.raffle_draws d where d.raffle_id = p_id) then raise exception 'raffle_drawn' using errcode = 'P0001'; end if;
  delete from public.raffle_manual m where m.raffle_id = p_id and (p_row is null or m.id = p_row);
end; $function$;

revoke all on function public.mod_raffle_manual_add(bigint, jsonb, text), public.mod_raffle_manual_del(bigint, bigint) from public, anon;
grant execute on function public.mod_raffle_manual_add(bigint, jsonb, text), public.mod_raffle_manual_del(bigint, bigint) to authenticated;

-- /mod list: people who can win (not chances), the chances, and the added lines.
do $$
declare d text := pg_get_functiondef('public.mod_raffles'::regproc);
        a text := $a$'pool', (select count(*) from private.raffle_eligible(r.id, r.rule, r.min_hours, r.include_mods, r.allow_past_winners, r.allow_repeat) e where e.can_win),$a$;
begin
  if position(a in d) = 0 then raise exception 'mod_raffles anchor missing'; end if;
  execute replace(d, a, $b$'pool', (select count(distinct coalesce(e.twitch_id, lower(e.login))) from private.raffle_eligible(r.id, r.rule, r.min_hours, r.include_mods, r.allow_past_winners, r.allow_repeat) e where e.can_win),
      'chances', (select count(*) from private.raffle_eligible(r.id, r.rule, r.min_hours, r.include_mods, r.allow_past_winners, r.allow_repeat) e where e.can_win),
      'manual', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'name', m.name, 'n', m.chances, 'source', m.source, 'by', m.added_by, 'at', m.added_at) order by m.id)
               from public.raffle_manual m where m.raffle_id = r.id), '[]'::jsonb),$b$);
end $$;

-- OBS piece: count people, and a sample without repeated names.
do $$
declare d text := pg_get_functiondef('private.raffle_part'::regproc);
        a1 text := $a$'count', (select count(*) from private.raffle_eligible(r.id, r.rule, r.min_hours, r.include_mods, r.allow_past_winners, r.allow_repeat)),$a$;
        a2 text := $a$select e.shown, md5(r.id::text || e.shown) as k from private.raffle_eligible$a$;
begin
  if position(a1 in d) = 0 or position(a2 in d) = 0 then raise exception 'raffle_part anchor missing'; end if;
  d := replace(d, a1, $b$'count', (select count(distinct coalesce(e.twitch_id, lower(e.login))) from private.raffle_eligible(r.id, r.rule, r.min_hours, r.include_mods, r.allow_past_winners, r.allow_repeat) e),$b$);
  d := replace(d, a2, $b$select distinct e.shown, md5(r.id::text || e.shown) as k from private.raffle_eligible$b$);
  execute d;
end $$;

-- Discord raffle won by a manual entry (no Discord account to tag): announce the name.
create or replace function private.on_raffle_discord_draw()
 returns trigger
 language plpgsql security definer set search_path to ''
as $function$
declare
  r public.raffles%rowtype;
  uid text := substring(new.twitch_id from '^discord:([0-9]+)$');
begin
  select * into r from public.raffles where id = new.raffle_id;
  if r.rule <> 'discord' then return new; end if;
  update public.raffles set on_stream = false where on_stream and id <> new.raffle_id;
  update public.raffles set on_stream = true where id = new.raffle_id and not on_stream;
  if uid is null then
    perform private.discord_send(r.discord_channel, 'say', null, null,
      format('Câștigător la tombola **%s**: **%s**!', r.prize, coalesce(new.shown_name, new.login)));
    return new;
  end if;
  perform private.discord_send(r.discord_channel, 'say', null, null,
    format('Câștigător la tombola **%s**: <@%s>!', r.prize, uid), uid);
  return new;
end; $function$;
