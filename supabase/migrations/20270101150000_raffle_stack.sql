-- Stacked raffle entries (owner, 16 Dec 2026): on a channel-points raffle a viewer can enter as many times as
-- they have points for (each redemption = one more chance), and the same person can also get chances from
-- the outside list (tasks the streamer gives elsewhere) and from wheel tickets. /mod shows each person's
-- chances by source and adds or removes outside chances one at a time.
-- Discord raffles stay one post per person.

-- One row per redemption (no longer one per person).
alter table public.raffle_entries drop constraint raffle_entries_pkey;
alter table public.raffle_entries add column id bigint generated always as identity primary key;
create unique index raffle_entries_redemption on public.raffle_entries (raffle_id, redemption_id);
create index raffle_entries_person on public.raffle_entries (raffle_id, twitch_id);

-- Every redemption enters (a repeated EventSub delivery of the same redemption is ignored).
do $$
declare d text := pg_get_functiondef('public.raffle_redeem(text,text,text,text,text)'::regprocedure);
        a text := E'  on conflict (raffle_id, twitch_id) do nothing;\n  get diagnostics n = row_count;\n  return case when n = 1 then ''entered'' else ''duplicate'' end;';
begin
  if position(a in d) = 0 then raise exception 'raffle_redeem anchor missing'; end if;
  execute replace(d, a, E'  on conflict (raffle_id, redemption_id) do nothing;\n  return ''entered'';');
end $$;

-- Discord: still one entry per person.
do $$
declare d text := pg_get_functiondef('public.mod_discord_decide'::regproc);
        a text := E'values (p.raffle_id, tid, lower(p.author_login), p.author_name, p.message_id)\n      on conflict (raffle_id, twitch_id) do nothing;';
begin
  if position(a in d) = 0 then raise exception 'mod_discord_decide anchor missing'; end if;
  execute replace(d, a, E'select p.raffle_id, tid, lower(p.author_login), p.author_name, p.message_id\n       where not exists (select 1 from public.raffle_entries x where x.raffle_id = p.raffle_id and x.twitch_id = tid);');
end $$;

-- «Mod test» crowd: fake entries no longer rely on the old one-per-person key.
do $$
declare d text := pg_get_functiondef('public.mod_test_crowd'::regproc);
        a text := 'on conflict (raffle_id, twitch_id) do nothing';
begin
  if position(a in d) = 0 then raise exception 'mod_test_crowd anchor missing'; end if;
  execute replace(d, a, 'on conflict do nothing');
end $$;

-- Each person's chances on one raffle: channel points / Discord, wheel tickets, outside list.
-- Outside names are matched to a person the same way the draw does (private.raffle_eligible).
create or replace function public.mod_raffle_people(p_id bigint)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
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
    who as (select k from ent union select k from tik union select k from man)
    select coalesce(jsonb_agg(jsonb_build_object(
             'key', w.k, 'name', coalesce(e.dn, t.dn, m.dn, e.login, t.login, m.login), 'login', coalesce(e.login, t.login, m.login),
             'tw', coalesce(e.n, 0), 'wheel', coalesce(t.n, 0), 'ext', coalesce(m.n, 0), 'rows', coalesce(m.rows, '[]'::jsonb),
             'total', coalesce(e.n, 0) + coalesce(t.n, 0) + coalesce(m.n, 0))
           order by coalesce(e.n, 0) + coalesce(t.n, 0) + coalesce(m.n, 0) desc, lower(coalesce(e.dn, t.dn, m.dn, e.login, t.login, m.login))), '[]'::jsonb)
      from who w left join ent e on e.k = w.k left join tik t on t.k = w.k left join man m on m.k = w.k);
end; $$;
revoke all on function public.mod_raffle_people(bigint) from public, anon;
grant execute on function public.mod_raffle_people(bigint) to authenticated;

-- One outside chance more (+1, by name) or less (−1, from that person's newest outside row).
create or replace function public.mod_raffle_manual_step(p_id bigint, p_name text, p_row bigint default null, p_delta integer default 1)
returns void language plpgsql security definer set search_path = '' as $$
declare
  r public.raffles%rowtype;
  nm text := btrim(coalesce(p_name, ''));
  rid bigint;
  c integer;
begin
  perform private.require_moderator();
  select * into r from public.raffles where id = p_id for update;
  if not found then raise exception 'no_raffle' using errcode = 'P0001'; end if;
  if r.ended_at is not null then raise exception 'raffle_ended' using errcode = 'P0001'; end if;
  if exists (select 1 from public.raffle_draws d where d.raffle_id = p_id) then raise exception 'raffle_drawn' using errcode = 'P0001'; end if;
  if p_delta = 1 then
    if char_length(nm) not between 1 and 40 then raise exception 'bad_manual' using errcode = 'P0001'; end if;
    select m.id into rid from public.raffle_manual m
     where m.raffle_id = p_id and lower(m.name) = lower(nm) and m.source is null and m.chances < 1000
     order by m.id desc limit 1;
    if rid is null then
      insert into public.raffle_manual (raffle_id, name, chances, source, added_by) values (p_id, nm, 1, null, private.me_login());
    else
      update public.raffle_manual set chances = chances + 1 where id = rid;
    end if;
    if (select sum(m.chances) from public.raffle_manual m where m.raffle_id = p_id) > 20000 then
      raise exception 'manual_too_many' using errcode = 'P0001';
    end if;
  elsif p_delta = -1 then
    select m.chances into c from public.raffle_manual m where m.id = p_row and m.raffle_id = p_id for update;
    if not found then raise exception 'not_found' using errcode = 'P0001'; end if;
    if c <= 1 then delete from public.raffle_manual where id = p_row;
    else update public.raffle_manual set chances = chances - 1 where id = p_row; end if;
  else
    raise exception 'bad_manual' using errcode = 'P0001';
  end if;
end; $$;
revoke all on function public.mod_raffle_manual_step(bigint, text, bigint, integer) from public, anon;
grant execute on function public.mod_raffle_manual_step(bigint, text, bigint, integer) to authenticated;
