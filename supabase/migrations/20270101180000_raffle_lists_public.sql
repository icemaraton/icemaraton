-- Public raffle lists (owner, 16 Dec 2026): «so each viewer can see exactly that they are registered and not
-- call rigged raffle». The site shows every raffle that has its own list (channel points, Discord, outside
-- list, wheel tickets) with each person's chances, built from private.raffle_eligible() — the same rows the
-- draw picks from (moderators, the streamer and past winners left out per the raffle's ticks). Names go
-- through public_name(), like everywhere else on the site.
-- Everyone can read it; it is cached for 15 s so hundreds of open pages cost one build. The client sends the
-- version it has (p_v) and gets only {v} back when nothing changed.

create table private.public_cache (
  key text primary key,
  v text not null,
  data jsonb not null,
  at timestamptz not null default now()
);

create or replace function private.raffle_lists_build()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(x.o order by x.rank, x.id), '[]'::jsonb) from (
    select r.id,
           case r.pinned when 'main' then 0 when 'fixed' then 1 else 2 end as rank,
           jsonb_build_object(
             'id', r.id, 'prize', r.prize, 'sponsor', r.sponsor, 'pinned', r.pinned, 'rule', r.rule, 'cost', r.points_cost,
             'open', r.entries_closed_at is null,
             'atStart', r.rule = 'points' and exists (select 1 from public.timer t where t.status = 'upcoming'),
             'wheel', exists (select 1 from public.prizes p where p.raffle_id = r.id and p.weight > 0),
             'external', r.pinned is distinct from 'fixed' and (r.pinned = 'main' or exists (select 1 from public.raffle_manual m where m.raffle_id = r.id)),
             'winners', coalesce((select jsonb_agg(public.public_name(d.login, d.login) order by d.id) from public.raffle_draws d where d.raffle_id = r.id), '[]'::jsonb),
             'list', coalesce((select jsonb_agg(jsonb_build_object('n', p.shown, 'c', p.c) order by p.c desc, lower(p.shown))
                                 from (select max(e.shown) as shown, count(*)::int as c
                                         from private.raffle_eligible(r.id, r.rule, r.min_hours, r.include_mods, r.allow_past_winners, r.allow_repeat) e
                                        where e.can_win
                                        group by coalesce(e.twitch_id, 'n:' || lower(e.login))) p), '[]'::jsonb)
           ) as o
      from public.raffles r
     where r.ended_at is null
       and (r.rule in ('points', 'discord') or r.pinned is not null
            or exists (select 1 from public.raffle_manual m where m.raffle_id = r.id)
            or exists (select 1 from public.raffle_tickets t where t.raffle_id = r.id))
  ) x;
$$;
revoke all on function private.raffle_lists_build() from public, anon, authenticated;

create or replace function public.raffle_lists(p_v text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  c private.public_cache%rowtype;
  d jsonb;
  v text;
begin
  select * into c from private.public_cache where key = 'raffle_lists';
  if not found or c.at < now() - interval '15 seconds' then
    if pg_try_advisory_xact_lock(hashtext('raffle_lists')) then
      d := private.raffle_lists_build();
      v := md5(d::text);
      insert into private.public_cache (key, v, data, at) values ('raffle_lists', v, d, now())
        on conflict (key) do update set v = excluded.v, data = excluded.data, at = excluded.at;
      c.v := v; c.data := d;
    elsif not found then
      d := private.raffle_lists_build();
      c.v := md5(d::text); c.data := d;
    end if;
  end if;
  if p_v is not null and p_v = c.v then return jsonb_build_object('v', c.v); end if;
  return jsonb_build_object('v', c.v, 'raffles', c.data);
end; $$;
revoke all on function public.raffle_lists(text) from public;
grant execute on function public.raffle_lists(text) to anon, authenticated;
