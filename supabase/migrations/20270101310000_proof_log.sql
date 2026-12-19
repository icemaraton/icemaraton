-- Proof log (owner, 19 Dec 2026): «the most important thing is the entries and players being on lists…
-- we should have some kind of evidence that users joined… so we will not be called that we rigged the raffles».
--
-- audit.log keeps every entry, change and removal on the raffles, bingo, wheel and vote tables, with the time
-- and who did it, plus the FULL list of chances at every draw (raffle_draws/bingo_draws keep only the
-- ≤300 names of the reel) and its SHA-256 fingerprint. It is append-only: updates, deletes and truncates are
-- refused. It sits in its own schema, so «Mod test» (which saves and restores public/private) never copies,
-- restores or wipes it; rows written during a test are marked test = true. Not exposed to the API: moderators
-- read it through public.mod_proof(). A raffle that has entries can no longer be deleted, only ended.

create schema if not exists audit;
revoke all on schema audit from public, anon, authenticated;

create table audit.log (
  id        bigint generated always as identity primary key,
  at        timestamptz not null default clock_timestamp(),
  tbl       text not null,
  op        text not null,          -- insert / update / delete / draw
  raffle_id bigint,
  by_login  text,
  test      boolean not null default false,
  old       jsonb,
  new       jsonb
);
create index log_raffle on audit.log (raffle_id, id) where raffle_id is not null;
create index log_tbl on audit.log (tbl, id);
revoke all on audit.log from public, anon, authenticated;

create function audit.append_only() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception 'proof_log_append_only' using errcode = 'P0001';
end $$;
create trigger log_append_only before update or delete on audit.log
  for each row execute function audit.append_only();
create trigger log_no_truncate before truncate on audit.log
  for each statement execute function audit.append_only();

-- Who made the change: the moderator or viewer logged in, «server» for Edge Functions (Twitch, TipeeeStream,
-- Discord), «automat» for the database's own jobs.
create function audit.who() returns text
language sql stable security definer set search_path = '' as $$
  select coalesce((select v.login from public.viewers v where v.id = (select auth.uid())),
                  case when coalesce(nullif(current_setting('request.jwt.claim.role', true), ''),
                                     nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role') = 'service_role'
                       then 'server' else 'automat' end);
$$;

create function audit.log_row() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  o jsonb;
  n jsonb;
  noise text[] := array['reward_creating_at', 'twitch_title_dirty', 'updated_at'];
begin
  if tg_op <> 'INSERT' then o := to_jsonb(old); end if;
  if tg_op <> 'DELETE' then n := to_jsonb(new); end if;
  if tg_op = 'UPDATE' and (o - noise) = (n - noise) then return null; end if;
  insert into audit.log (tbl, op, raffle_id, by_login, test, old, new)
  values (tg_table_name, lower(tg_op),
          case when tg_table_name = 'raffles' then (coalesce(n, o) ->> 'id')::bigint
               else (coalesce(n, o) ->> 'raffle_id')::bigint end,
          audit.who(), coalesce(private.test_active(), false), o, n);
  return null;
end $$;

do $$
declare t text;
begin
  foreach t in array array['raffles', 'raffle_entries', 'raffle_tickets', 'raffle_manual', 'raffle_discord_posts',
                           'raffle_draws', 'bingo_settings', 'bingo_items', 'bingo_picks', 'bingo_draws', 'spins',
                           'vote_rounds', 'round_challenges', 'votes', 'code_claims', 'donation_task_queue'] loop
    execute format('create trigger proof_log after insert or update or delete on public.%I
                    for each row execute function audit.log_row()', t);
  end loop;
end $$;

-- The full list at a draw: one element per chance, as the draw saw it, and its fingerprint.
create function audit.draw_list(p_kind text, p_draw bigint, p_raffle bigint, p_list jsonb) returns void
language sql security definer set search_path = '' as $$
  insert into audit.log (tbl, op, raffle_id, by_login, test, new)
  values (p_kind || '_list', 'draw', p_raffle, audit.who(), coalesce(private.test_active(), false),
          jsonb_build_object('draw_id', p_draw, 'chances', jsonb_array_length(p_list),
                             'fingerprint', encode(sha256(convert_to(p_list::text, 'UTF8')), 'hex'),
                             'list', p_list));
$$;

-- Hook the two draw functions: same draw, plus the full list in the log.
do $$
declare def text;
begin
  def := pg_get_functiondef('public.mod_raffle_draw(bigint)'::regprocedure);
  if position(E'pool jsonb;\nbegin' in def) = 0 or position(E'private.me_login());\n  perform private.alert(' in def) = 0 then
    raise exception 'mod_raffle_draw changed: patch by hand';
  end if;
  def := replace(def, E'pool jsonb;\nbegin', E'pool jsonb;\n  did bigint;\nbegin');
  def := replace(def, E'private.me_login());\n  perform private.alert(',
                 E'private.me_login())\n    returning id into did;\n  perform audit.draw_list(''raffle'', did, r.id, full_list);\n  perform private.alert(');
  execute def;

  def := pg_get_functiondef('public.mod_bingo_draw()'::regprocedure);
  if position(E'pool jsonb;\nbegin' in def) = 0 or position(E'now());\n  return w ->> ''login'';' in def) = 0 then
    raise exception 'mod_bingo_draw changed: patch by hand';
  end if;
  def := replace(def, E'pool jsonb;\nbegin', E'pool jsonb;\n  did bigint;\nbegin');
  def := replace(def, E'now());\n  return w ->> ''login'';',
                 E'now())\n    returning id into did;\n  perform audit.draw_list(''bingo'', did, null, full_list);\n  return w ->> ''login'';');
  execute def;

  -- A raffle with entries can only be ended, never deleted.
  def := pg_get_functiondef('public.mod_raffle_delete(bigint)'::regprocedure);
  if position(E'  select twitch_reward_id into rid' in def) = 0 then
    raise exception 'mod_raffle_delete changed: patch by hand';
  end if;
  def := replace(def, E'  select twitch_reward_id into rid',
    E'  if exists (select 1 from public.raffle_entries e where e.raffle_id = p_id)\n     or exists (select 1 from public.raffle_tickets t where t.raffle_id = p_id)\n     or exists (select 1 from public.raffle_manual m where m.raffle_id = p_id)\n     or exists (select 1 from public.raffle_discord_posts d where d.raffle_id = p_id) then\n    raise exception ''raffle_delete_entries'' using errcode = ''P0001'';\n  end if;\n  select twitch_reward_id into rid');
  execute def;
end $$;

-- /mod «Descarcă dovezile»: everything the log holds for one raffle (p_raffle), or for bingo (null).
-- Test rows are left out.
create function public.mod_proof(p_raffle bigint default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_moderator();
  return jsonb_build_object(
    'now', now(),
    'raffle', (select jsonb_build_object('id', r.id, 'prize', r.prize, 'sponsor', r.sponsor, 'rule', r.rule,
                                         'points_cost', r.points_cost, 'created_at', r.created_at)
                 from public.raffles r where r.id = p_raffle),
    'log', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'at', l.at, 'tbl', l.tbl, 'op', l.op,
                                                         'by', l.by_login, 'old', l.old, 'new', l.new) order by l.id)
                       from audit.log l
                      where not l.test
                        and case when p_raffle is null
                                 then l.tbl in ('bingo_settings', 'bingo_items', 'bingo_picks', 'bingo_draws', 'bingo_list')
                                 else l.raffle_id = p_raffle and l.tbl <> 'spins' end), '[]'::jsonb),
    -- bingo rows name viewers by id
    'names', case when p_raffle is null then
               (select coalesce(jsonb_object_agg(v.id::text, coalesce(v.display_name, v.login)), '{}'::jsonb)
                  from public.viewers v
                 where v.id in (select (coalesce(l.new, l.old) ->> 'viewer_id')::uuid from audit.log l
                                 where l.tbl in ('bingo_picks', 'bingo_draws') and coalesce(l.new, l.old) ? 'viewer_id'))
             else '{}'::jsonb end,
    'items', case when p_raffle is null then
               (select coalesce(jsonb_object_agg(b.id::text, b.label), '{}'::jsonb) from public.bingo_items b)
             else '{}'::jsonb end);
end $$;
revoke all on function public.mod_proof(bigint) from public, anon;
grant execute on function public.mod_proof(bigint) to authenticated;
