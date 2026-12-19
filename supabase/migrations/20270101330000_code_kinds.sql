-- Two kinds of secret code (owner, 19 Dec 2026): «rotire» (+1 bonus wheel spin, as before) and
-- «puncte» (+1 point for a sponsor, ASUS ROG for now: a per-viewer tally on the site and /mod,
-- used for something decided later). Both show in the same OBS piece, whose header says which.
-- The streamer or a moderator can type the code as a word (Romanian letters match with or
-- without diacritics); empty = random, as before. One live code per kind at a time.

alter table public.secret_codes add column if not exists kind text not null default 'spin';
do $$ begin
  alter table public.secret_codes add constraint secret_codes_kind check (kind in ('spin', 'points'));
exception when duplicate_object then null; end $$;

-- The form a code is compared in: no diacritics, letters and digits only, upper case.
create or replace function private.code_norm(t text)
returns text language sql immutable set search_path to '' as $$
  select upper(regexp_replace(translate(coalesce(t, ''), 'ĂÂÎȘȚŞŢăâîșțşţ', 'AAISTSTaaistst'), '[^A-Za-z0-9]', '', 'g'))
$$;
revoke all on function private.code_norm(text) from public, anon, authenticated;

drop function if exists private.show_code(text, integer, text);
create function private.show_code(p_sponsor text, p_minutes integer, p_by text,
                                  p_kind text default 'spin', p_word text default null)
returns public.secret_codes language plpgsql security definer set search_path to '' as $$
declare
  o private.code_settings%rowtype;
  alphabet text;
  c text;
  half integer;
  tries integer := 0;
  r public.secret_codes%rowtype;
  sp text := left(nullif(btrim(coalesce(p_sponsor, '')), ''), 60);
  w text := nullif(upper(btrim(coalesce(p_word, ''))), '');
begin
  if p_minutes is null or p_minutes not between 1 and 60 then
    raise exception 'bad_minutes' using errcode = 'P0001';
  end if;
  if coalesce(p_kind, 'spin') not in ('spin', 'points') then raise exception 'bad_kind' using errcode = 'P0001'; end if;
  if p_kind = 'points' and sp is null then raise exception 'points_need_sponsor' using errcode = 'P0001'; end if;
  if w is not null then
    if w !~ '^[A-ZĂÂÎȘȚŞŢ0-9-]+$' or length(private.code_norm(w)) not between 4 and 16 then
      raise exception 'bad_word' using errcode = 'P0001';
    end if;
    -- Never the same as an earlier code (entries are per code, so a repeat could be claimed twice).
    if exists (select 1 from public.secret_codes s where private.code_norm(s.code) = private.code_norm(w)) then
      raise exception 'code_used' using errcode = 'P0001';
    end if;
    c := w;
  else
    select * into o from private.code_settings where id = 1;
    alphabet := case o.chars when 'digits' then '0123456789'
                             when 'letters' then 'ABCDEFGHJKLMNPQRSTUVWXYZ'
                             else 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789' end;
    half := case when o.len >= 6 then o.len / 2 else 0 end;   -- a dash in the middle from 6 characters
    loop
      tries := tries + 1;
      c := '';
      for i in 1..o.len loop
        c := c || substr(alphabet, 1 + floor(random() * length(alphabet))::integer, 1);
        if i = half then c := c || '-'; end if;
      end loop;
      exit when not exists (select 1 from public.secret_codes s where private.code_norm(s.code) = private.code_norm(c));
      if tries >= 1000 then raise exception 'no_free_code' using errcode = 'P0001'; end if;
    end loop;
  end if;
  select * into o from private.code_settings where id = 1;
  -- A new code ends the live code of the same kind only.
  update public.secret_codes set expires_at = now() where expires_at > now() and kind = coalesce(p_kind, 'spin');
  insert into public.secret_codes (code, sponsor, expires_at, created_by, max_claims, screen_secs, kind)
    values (c, sp, now() + make_interval(mins => p_minutes), p_by, o.max_claims, o.screen_secs, coalesce(p_kind, 'spin'))
    returning * into r;
  return r;
end; $$;
revoke all on function private.show_code(text, integer, text, text, text) from public, anon, authenticated;

-- /mod «Arată pe stream»: p_opts may carry kind and word (per code, not saved as settings).
create or replace function public.mod_code_show(p_sponsor text, p_minutes integer default 10, p_opts jsonb default null)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare
  r public.secret_codes%rowtype;
begin
  perform private.require_moderator();
  if p_opts is not null then
    if coalesce(p_opts ->> 'chars', 'mixed') not in ('mixed', 'digits', 'letters') then raise exception 'bad_chars' using errcode = 'P0001'; end if;
    if coalesce((p_opts ->> 'len')::integer, 6) not between 4 and 10 then raise exception 'bad_len' using errcode = 'P0001'; end if;
    if coalesce((p_opts ->> 'screen')::integer, 60) not between 10 and 600 then raise exception 'bad_screen' using errcode = 'P0001'; end if;
    if coalesce(nullif((p_opts ->> 'max')::integer, 0), 1) not between 1 and 100000 then raise exception 'bad_max' using errcode = 'P0001'; end if;
    update private.code_settings set
      chars = coalesce(p_opts ->> 'chars', 'mixed'),
      len = coalesce((p_opts ->> 'len')::integer, 6),
      screen_secs = coalesce((p_opts ->> 'screen')::integer, 60),
      max_claims = nullif((p_opts ->> 'max')::integer, 0),
      minutes = coalesce(p_minutes, minutes)
    where id = 1;
  end if;
  r := private.show_code(p_sponsor, p_minutes, private.me_login(),
                         coalesce(p_opts ->> 'kind', 'spin'), p_opts ->> 'word');
  return jsonb_build_object('code', r.code, 'sponsor', r.sponsor, 'expires_at', r.expires_at, 'kind', r.kind);
end; $$;

-- «Oprește» on one code (or every live code without an id).
drop function if exists public.mod_code_end();
create function public.mod_code_end(p_id bigint default null)
returns void language plpgsql security definer set search_path to '' as $$
begin
  perform private.require_moderator();
  update public.secret_codes set expires_at = now() where expires_at > now() and (p_id is null or id = p_id);
end; $$;
revoke all on function public.mod_code_end(bigint) from public, anon;
grant execute on function public.mod_code_end(bigint) to authenticated;

create or replace function public.mod_codes()
returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  perform private.require_moderator();
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', c.id, 'kind', c.kind, 'code', c.code, 'sponsor', c.sponsor, 'shown_at', c.shown_at,
                                        'expires_at', c.expires_at, 'max', c.max_claims, 'screen', c.screen_secs,
                                        'claims', (select count(*) from public.code_claims k where k.code_id = c.id))
                     order by c.shown_at desc)
    from (select * from public.secret_codes order by shown_at desc limit 20) c
  ), '[]'::jsonb);
end; $$;

-- /mod: every viewer's points per sponsor (one point per «puncte» code they typed).
create or replace function public.mod_code_points()
returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  perform private.require_moderator();
  return coalesce((
    select jsonb_agg(jsonb_build_object('sponsor', s.sponsor, 'people', s.people, 'points', s.points, 'rows', s.rows) order by s.sponsor)
    from (
      select x.sponsor, count(*) people, sum(x.n) points,
             jsonb_agg(jsonb_build_object('name', x.name, 'points', x.n) order by x.n desc, lower(x.name)) rows
      from (
        select c.sponsor, coalesce(v.display_name, v.login, '?') name, count(*) n
        from public.code_claims k join public.secret_codes c on c.id = k.code_id
        join public.viewers v on v.id = k.viewer_id
        where c.kind = 'points'
        group by c.sponsor, v.id, v.display_name, v.login
      ) x group by x.sponsor
    ) s
  ), '[]'::jsonb);
end; $$;
revoke all on function public.mod_code_points() from public, anon;
grant execute on function public.mod_code_points() to authenticated;

-- The viewer types a code: a spin code gives a bonus spin, a points code one point for its sponsor.
create or replace function public.claim_code(p_code text)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare
  me uuid := (select auth.uid());
  norm text := private.code_norm(p_code);
  c public.secret_codes%rowtype;
  claimed integer;
  left_spins integer;
  pts integer;
begin
  if me is null or not exists (select 1 from public.viewers v where v.id = me) then
    raise exception 'not_logged_in' using errcode = '28000';
  end if;
  -- One claim at a time per viewer: the attempt limit can't be raced either.
  perform pg_advisory_xact_lock(hashtext('claim:' || me::text));
  if (select count(*) from public.code_attempts a where a.viewer_id = me and a.at > now() - interval '1 minute') >= 6 then
    raise exception 'too_many_attempts' using errcode = 'P0001';
  end if;
  insert into public.code_attempts (viewer_id) values (me);
  delete from public.code_attempts where at < now() - interval '1 day';
  -- The code's row is locked, so the entry limit holds when many type it at once.
  select * into c from public.secret_codes s
    where private.code_norm(s.code) = norm and s.shown_at <= now() and s.expires_at > now()
    order by s.shown_at desc limit 1
    for update;
  if not found then
    return jsonb_build_object('error', 'bad_code');
  end if;
  if exists (select 1 from public.code_claims k where k.code_id = c.id and k.viewer_id = me) then
    return jsonb_build_object('error', 'already_claimed');
  end if;
  if c.max_claims is not null and (select count(*) from public.code_claims k where k.code_id = c.id) >= c.max_claims then
    return jsonb_build_object('error', 'code_used_up');
  end if;
  insert into public.code_claims (code_id, viewer_id) values (c.id, me) on conflict do nothing;
  get diagnostics claimed = row_count;
  if claimed = 0 then
    return jsonb_build_object('error', 'already_claimed');
  end if;
  if c.kind = 'points' then
    select count(*) into pts from public.code_claims k join public.secret_codes s on s.id = k.code_id
      where k.viewer_id = me and s.kind = 'points' and s.sponsor is not distinct from c.sponsor;
    return jsonb_build_object('kind', 'points', 'sponsor', c.sponsor, 'points', pts);
  end if;
  update public.viewers set bonus_spins = bonus_spins + 1 where id = me returning bonus_spins into left_spins;
  return jsonb_build_object('kind', 'spin', 'sponsor', c.sponsor, 'bonus_spins', left_spins);
end; $$;

-- OBS: the newest live code, with its kind.
drop function if exists public.overlay_code(text);
create function public.overlay_code(p_key text)
returns table(code text, sponsor text, expires_at timestamptz, screen_secs integer, kind text)
language plpgsql stable security definer set search_path to '' as $$
begin
  if p_key is null or p_key is distinct from (select decrypted_secret from vault.decrypted_secrets where name = 'overlay_key') then
    return;
  end if;
  return query select c.code, c.sponsor, c.expires_at, c.screen_secs, c.kind from public.secret_codes c
    where c.shown_at <= now() and c.expires_at > now()
      and (c.max_claims is null or (select count(*) from public.code_claims k where k.code_id = c.id) < c.max_claims)
    order by c.shown_at desc limit 1;
end; $$;
revoke all on function public.overlay_code(text) from public;
grant execute on function public.overlay_code(text) to anon, authenticated;

-- The site: the viewer's points per sponsor.
create or replace function public.my_state(p_round integer default null)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare
  base jsonb := private.my_state_v2(p_round);
  v public.viewers%rowtype;
begin
  if base is null then return null; end if;
  select * into v from public.viewers where id = auth.uid();
  return base || jsonb_build_object('raffleWon', (
    select jsonb_build_object('id', d.id, 'prize', r.prize, 'sponsor', r.sponsor, 'at', d.drawn_at)
      from public.raffle_draws d join public.raffles r on r.id = d.raffle_id
      where d.drawn_at > now() - interval '7 days'
        and ((v.twitch_id is not null and d.twitch_id = v.twitch_id) or (d.twitch_id is null and lower(d.login) = lower(coalesce(v.display_name, v.login))))
      order by d.id desc limit 1),
    'codePoints', (
    select jsonb_agg(jsonb_build_object('sponsor', x.sponsor, 'points', x.n) order by x.sponsor)
      from (select s.sponsor, count(*) n from public.code_claims k join public.secret_codes s on s.id = k.code_id
            where k.viewer_id = v.id and s.kind = 'points' group by s.sponsor) x));
end; $$;
