-- Wheel fully editable (owner, 14 Dec 2026): moderators add, remove and reorder slices on /mod
-- (ACTIVITĂȚI → Roata), 2 to 16. Each spin now keeps its prize (name, sponsor, win or not) so a
-- slice removed, moved or renamed later never changes a win already made («De dat», wins list,
-- sponsor report, Discord alerts).

-- 1. Spins keep their prize.
alter table public.spins
  add column prize_label   text,
  add column prize_sponsor text,
  add column prize_is_win  boolean;
update public.spins s set prize_label = p.win_label, prize_sponsor = p.sponsor, prize_is_win = p.is_win
  from public.prizes p where p.position = s.prize_position and s.prize_label is null;
update public.spins set prize_is_win = false where prize_is_win is null;
alter table public.spins alter column prize_is_win set not null, alter column prize_is_win set default false;
alter table public.spins drop constraint if exists spins_prize_position_fkey;

-- 2. Up to 16 slices.
alter table public.prizes drop constraint if exists prizes_position_check;
alter table public.prizes add constraint prizes_position_check check (position between 0 and 15);

-- 3. Save the whole wheel: 2–16 slices, in order; slices past the end are removed.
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
                or coalesce(e ->> 'is_win', 'true') not in ('true', 'false')) then
    raise exception 'bad_prizes' using errcode = 'P0001';
  end if;
  if not exists (select 1 from jsonb_array_elements(p_prizes) e where coalesce(e ->> 'weight', '1')::integer > 0) then
    raise exception 'no_prizes' using errcode = 'P0001';
  end if;
  delete from public.prizes where position >= n;
  for x in select * from jsonb_array_elements(p_prizes) loop
    insert into public.prizes (position, short_label, full_label, win_label, sponsor, is_win, weight)
      values (pos, btrim(x ->> 'short_label'), btrim(x ->> 'full_label'),
              coalesce(nullif(btrim(coalesce(x ->> 'win_label', '')), ''), btrim(x ->> 'full_label')),
              left(nullif(btrim(coalesce(x ->> 'sponsor', '')), ''), 60),
              coalesce((x ->> 'is_win')::boolean, true), coalesce((x ->> 'weight')::integer, 1))
    on conflict (position) do update set
      short_label = excluded.short_label, full_label = excluded.full_label, win_label = excluded.win_label,
      sponsor = excluded.sponsor, is_win = excluded.is_win, weight = excluded.weight;
    pos := pos + 1;
  end loop;
end; $function$;

-- 4. A spin records its prize.
do $$
declare d text := pg_get_functiondef('public.spin()'::regprocedure);
        a text := $a$insert into public.spins (twitch_id, user_login, prize_position, bonus)
    values (me.twitch_id, coalesce(me.login, me.display_name, me.twitch_id), p.position, use_bonus)$a$;
begin
  if position(a in d) = 0 then raise exception 'spin anchor missing'; end if;
  execute replace(d, a, $b$insert into public.spins (twitch_id, user_login, prize_position, bonus, prize_label, prize_sponsor, prize_is_win)
    values (me.twitch_id, coalesce(me.login, me.display_name, me.twitch_id), p.position, use_bonus, p.win_label, p.sponsor, p.is_win)$b$);
end $$;

-- 5. Everything that shows a win reads the spin's own prize.
create or replace function public.mod_prizes_due()
 returns jsonb
 language plpgsql stable security definer set search_path to ''
as $function$
declare
  bp text;
  bs text;
begin
  perform private.require_moderator();
  select prize, prize_sponsor into bp, bs from public.bingo_settings where id = 1;
  return jsonb_build_object(
    'due', coalesce((select jsonb_agg(x order by x ->> 'at') from (
        select jsonb_build_object('kind', 'roata', 'id', s.id, 'login', s.user_login, 'prize', s.prize_label, 'sponsor', s.prize_sponsor, 'at', s.created_at) x
          from public.spins s where s.prize_is_win and s.fulfilled_at is null
        union all
        select jsonb_build_object('kind', 'bingo', 'id', d.id, 'login', d.login, 'prize', bp, 'sponsor', bs, 'at', d.drawn_at)
          from public.bingo_draws d where d.given_at is null
        union all
        select jsonb_build_object('kind', 'tombola', 'id', d.id, 'login', d.login, 'prize', r.prize, 'sponsor', r.sponsor, 'at', d.drawn_at)
          from public.raffle_draws d join public.raffles r on r.id = d.raffle_id where d.given_at is null) q), '[]'::jsonb),
    'given', coalesce((select jsonb_agg(x order by x ->> 'given_at' desc) from (
        select * from (
          select jsonb_build_object('kind', 'roata', 'login', s.user_login, 'prize', s.prize_label, 'given_at', s.fulfilled_at) x
            from public.spins s where s.prize_is_win and s.fulfilled_at is not null
          union all
          select jsonb_build_object('kind', 'bingo', 'login', d.login, 'prize', bp, 'given_at', d.given_at, 'by', d.given_by)
            from public.bingo_draws d where d.given_at is not null
          union all
          select jsonb_build_object('kind', 'tombola', 'login', d.login, 'prize', r.prize, 'given_at', d.given_at, 'by', d.given_by)
            from public.raffle_draws d join public.raffles r on r.id = d.raffle_id where d.given_at is not null) a
        order by x ->> 'given_at' desc limit 15) q), '[]'::jsonb));
end; $function$;

do $$
declare d text;
begin
  -- Discord alert for a prize to give.
  d := pg_get_functiondef('private.autopilot_tick'::regproc);
  if position('z.win_label from public.spins s join public.prizes z on z.position = s.prize_position' in d) = 0
     or position('where s.id > wm and z.is_win and' in d) = 0 then raise exception 'autopilot anchor missing'; end if;
  d := replace(d, 'z.win_label from public.spins s join public.prizes z on z.position = s.prize_position', 's.prize_label as win_label from public.spins s');
  d := replace(d, 'where s.id > wm and z.is_win and', 'where s.id > wm and s.prize_is_win and');
  execute d;

  -- «Ultimele premii» on the site.
  d := pg_get_functiondef('private.compute_part_base'::regproc);
  if position($a$'prize', p.win_label,$a$ in d) = 0 or position($a$'sponsor', p.sponsor, 'at', s.created_at)$a$ in d) = 0
     or position($a$join public.prizes p on p.position = s.prize_position where p.is_win), '[]'::jsonb);$a$ in d) = 0 then
    raise exception 'compute_part_base anchor missing';
  end if;
  d := replace(d, $a$'prize', p.win_label,$a$, $b$'prize', s.prize_label,$b$);
  d := replace(d, $a$'sponsor', p.sponsor, 'at', s.created_at)$a$, $b$'sponsor', s.prize_sponsor, 'at', s.created_at)$b$);
  d := replace(d, $a$join public.prizes p on p.position = s.prize_position where p.is_win), '[]'::jsonb);$a$, $b$where s.prize_is_win), '[]'::jsonb);$b$);
  execute d;

  -- Sponsor report: wins of a sponsor's slice, even if the slice is gone.
  d := pg_get_functiondef('public.mod_sponsor_report'::regproc);
  if position('from public.spins sp join public.prizes p on p.position = sp.prize_position' in d) = 0
     or position('where p.sponsor = n.sponsor and p.is_win),' in d) = 0
     or position('union select sponsor from public.prizes where sponsor is not null' in d) = 0 then raise exception 'report anchor missing'; end if;
  d := replace(d, 'from public.spins sp join public.prizes p on p.position = sp.prize_position', 'from public.spins sp');
  d := replace(d, 'where p.sponsor = n.sponsor and p.is_win),', 'where sp.prize_sponsor = n.sponsor and sp.prize_is_win),');
  d := replace(d, 'union select sponsor from public.prizes where sponsor is not null',
                  'union select sponsor from public.prizes where sponsor is not null
        union select prize_sponsor from public.spins where prize_sponsor is not null');
  execute d;
end $$;
