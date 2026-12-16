-- Raffles on the site, per viewer (owner, 16 Dec 2026): «instead of this entire list since can be 1000+ viewers
-- entries… for each individual, where they have entries and how many… we hide others». The public call keeps
-- only totals (people, chances, winners); no names. A logged-in viewer gets their own entries per raffle from
-- public.my_raffles(): channel points / Discord, wheel tickets, outside list, and whether they can win.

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
             'people', e.people, 'chances', e.chances
           ) as o
      from public.raffles r
      cross join lateral (
        select count(distinct coalesce(q.twitch_id, 'n:' || lower(q.login)))::int as people, count(*)::int as chances
          from private.raffle_eligible(r.id, r.rule, r.min_hours, r.include_mods, r.allow_past_winners, r.allow_repeat) q
         where q.can_win) e
     where r.ended_at is null
       and (r.rule in ('points', 'discord') or r.pinned is not null
            or exists (select 1 from public.raffle_manual m where m.raffle_id = r.id)
            or exists (select 1 from public.raffle_tickets t where t.raffle_id = r.id))
  ) x;
$$;
revoke all on function private.raffle_lists_build() from public, anon, authenticated;
-- The old cached copy still has names: drop it so the next call rebuilds.
delete from private.public_cache where key = 'raffle_lists';

create or replace function public.my_raffles()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v public.viewers%rowtype;
begin
  select * into v from public.viewers where id = (select auth.uid());
  if not found then return '[]'::jsonb; end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', r.id, 'tw', m.tw, 'wheel', m.wheel, 'ext', m.ext,
             'can', m.tw + m.wheel + m.ext = 0 or exists (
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
                          where x.raffle_id = r.id and lower(x.name) in (lower(v.login), lower(v.display_name))), 0)::int as ext) m
     where r.ended_at is null
       and (r.rule in ('points', 'discord') or r.pinned is not null
            or exists (select 1 from public.raffle_manual x where x.raffle_id = r.id)
            or exists (select 1 from public.raffle_tickets t where t.raffle_id = r.id))
  );
end; $$;
revoke all on function public.my_raffles() from public, anon;
grant execute on function public.my_raffles() to authenticated;

create index if not exists raffle_tickets_person on public.raffle_tickets (raffle_id, twitch_id);
