-- Short title for a points raffle's reward on Twitch (owner, 18 Dec 2026): Twitch allows 45 characters, so the
-- bundles' full prize names were cut («Tombolă: Căști Baseus Bowie H1i + Încărcător…»). /mod → PREMII → Tombole →
-- «Titlu pe Twitch» (max 36, the reward reads «Tombolă: <title>»); empty = the prize name as before.
-- A change while the reward is already on Twitch renames it there (raffle_reward_plan 'update').

alter table public.raffles
  add column if not exists twitch_title text check (twitch_title is null or length(twitch_title) between 1 and 36),
  add column if not exists twitch_title_dirty boolean not null default false;

create or replace function public.mod_raffle_twitch_title(p_id bigint, p_title text)
returns void language plpgsql security definer set search_path to '' as $$
declare
  r public.raffles%rowtype;
  t text := nullif(btrim(coalesce(p_title, '')), '');
begin
  perform private.require_moderator();
  select * into r from public.raffles where id = p_id for update;
  if not found then raise exception 'no_raffle' using errcode = 'P0001'; end if;
  if r.ended_at is not null then raise exception 'raffle_ended' using errcode = 'P0001'; end if;
  if r.rule <> 'points' then raise exception 'not_points' using errcode = 'P0001'; end if;
  if length(t) > 36 then raise exception 'title_too_long' using errcode = 'P0001'; end if;
  update public.raffles
     set twitch_title = t,
         twitch_title_dirty = (twitch_reward_id is not null and t is distinct from r.twitch_title)
   where id = p_id;
end; $$;
revoke all on function public.mod_raffle_twitch_title(bigint, text) from public, anon;
grant execute on function public.mod_raffle_twitch_title(bigint, text) to authenticated;

-- The plan: new rewards carry the short title; rewards already on Twitch get renamed.
do $$
declare
  def text := pg_get_functiondef('public.raffle_reward_plan()'::regprocedure);
  a1 text := $q$jsonb_build_object('id', id, 'prize', prize, 'cost', points_cost)$q$;
  a2 text := $q$    'trash', coalesce($q$;
begin
  if (length(def) - length(replace(def, a1, ''))) / length(a1) <> 1 then raise exception 'plan anchor 1'; end if;
  if (length(def) - length(replace(def, a2, ''))) / length(a2) <> 1 then raise exception 'plan anchor 2'; end if;
  def := replace(def, a1, $q$jsonb_build_object('id', id, 'prize', prize, 'title', twitch_title, 'cost', points_cost)$q$);
  def := replace(def, a2, $q$    'update', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'reward', twitch_reward_id, 'title', twitch_title, 'prize', prize))
                        from public.raffles where twitch_reward_id is not null and twitch_title_dirty and entries_closed_at is null), '[]'::jsonb),
$q$ || a2);
  execute def;
end $$;

do $$
declare
  def text := pg_get_functiondef('public.raffle_reward_done(jsonb)'::regprocedure);
  a text := $q$  update private.raffle_reward_trash set removed_at = now()$q$;
begin
  if (length(def) - length(replace(def, a, ''))) / length(a) <> 1 then raise exception 'done anchor'; end if;
  execute replace(def, a, $q$  -- Renamed on Twitch (or refused: the error shows on /mod); either way it's not retried.
  for x in select * from jsonb_array_elements(coalesce(p -> 'updated', '[]'::jsonb)) loop
    update public.raffles set twitch_title_dirty = false, reward_error = nullif(x ->> 'error', '')
      where id = (x ->> 'id')::bigint;
  end loop;
$q$ || a);
end $$;

do $$
declare
  def text := pg_get_functiondef('public.mod_raffles()'::regprocedure);
  a text := $q$'links', r.links,$q$;
begin
  if (length(def) - length(replace(def, a, ''))) / length(a) <> 1 then raise exception 'mod_raffles anchor'; end if;
  execute replace(def, a, a || $q$ 'twitch_title', r.twitch_title,$q$);
end $$;

-- Short names for the two bundles (18 Dec 2026).
update public.raffles set twitch_title = 'Baseus bundle' where id = 19 and twitch_title is null;
update public.raffles set twitch_title = 'HyperX bundle' where id = 20 and twitch_title is null;
