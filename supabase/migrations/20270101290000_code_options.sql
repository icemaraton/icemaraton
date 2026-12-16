-- Secret code options on /mod (owner, 16 Dec 2026): what the code is made of (letters and digits, digits only,
-- letters only) and its length, how long it stays on screen, and how many viewers can use it (empty = no limit).
-- Saved as the defaults at each «Arată pe stream», so planned codes («Programate») use them too.
-- A code that reached its limit refuses further entries and leaves the OBS piece at once.

alter table public.secret_codes
  add column if not exists max_claims integer check (max_claims is null or max_claims between 1 and 100000),
  add column if not exists screen_secs integer not null default 60 check (screen_secs between 10 and 600);

create table if not exists private.code_settings (
  id          integer primary key default 1 check (id = 1),
  chars       text not null default 'mixed' check (chars in ('mixed', 'digits', 'letters')),
  len         integer not null default 6 check (len between 4 and 10),
  minutes     integer not null default 10 check (minutes between 1 and 60),
  screen_secs integer not null default 60 check (screen_secs between 10 and 600),
  max_claims  integer check (max_claims is null or max_claims between 1 and 100000)
);
insert into private.code_settings (id) values (1) on conflict do nothing;

-- Setup, like private.settings: kept across «Mod test».
create or replace function private.test_keep()
returns text[] language sql immutable as $$
  select array['private.test_session', 'private.test_fakes', 'private.state_parts', 'private.tipeee_state',
               'private.settings', 'private.mod_checklist', 'public.viewers', 'private.code_settings'];
$$;

create or replace function private.show_code(p_sponsor text, p_minutes integer, p_by text)
returns public.secret_codes language plpgsql security definer set search_path to '' as $$
declare
  o private.code_settings%rowtype;
  alphabet text;
  c text;
  half integer;
  tries integer := 0;
  r public.secret_codes%rowtype;
begin
  if p_minutes is null or p_minutes not between 1 and 60 then
    raise exception 'bad_minutes' using errcode = 'P0001';
  end if;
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
    -- Never the same characters as an earlier code (entries ignore the dash).
    exit when not exists (select 1 from public.secret_codes s where replace(s.code, '-', '') = replace(c, '-', ''));
    if tries >= 1000 then raise exception 'no_free_code' using errcode = 'P0001'; end if;
  end loop;
  update public.secret_codes set expires_at = now() where expires_at > now();
  insert into public.secret_codes (code, sponsor, expires_at, created_by, max_claims, screen_secs)
    values (c, left(nullif(btrim(coalesce(p_sponsor, '')), ''), 60), now() + make_interval(mins => p_minutes), p_by,
            o.max_claims, o.screen_secs)
    returning * into r;
  return r;
end; $$;
revoke all on function private.show_code(text, integer, text) from public, anon, authenticated;

drop function if exists public.mod_code_show(text, integer);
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
  r := private.show_code(p_sponsor, p_minutes, private.me_login());
  return jsonb_build_object('code', r.code, 'sponsor', r.sponsor, 'expires_at', r.expires_at);
end; $$;
revoke all on function public.mod_code_show(text, integer, jsonb) from public, anon;
grant execute on function public.mod_code_show(text, integer, jsonb) to authenticated;

create or replace function public.mod_code_options()
returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  perform private.require_moderator();
  return (select jsonb_build_object('chars', o.chars, 'len', o.len, 'minutes', o.minutes, 'screen', o.screen_secs, 'max', o.max_claims)
          from private.code_settings o where o.id = 1);
end; $$;
revoke all on function public.mod_code_options() from public, anon;
grant execute on function public.mod_code_options() to authenticated;

create or replace function public.mod_codes()
returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  perform private.require_moderator();
  return coalesce((
    select jsonb_agg(jsonb_build_object('code', c.code, 'sponsor', c.sponsor, 'shown_at', c.shown_at,
                                        'expires_at', c.expires_at, 'max', c.max_claims, 'screen', c.screen_secs,
                                        'claims', (select count(*) from public.code_claims k where k.code_id = c.id))
                     order by c.shown_at desc)
    from (select * from public.secret_codes order by shown_at desc limit 20) c
  ), '[]'::jsonb);
end; $$;

-- Entries: the code's row is locked, so the limit holds when many type it at once.
create or replace function public.claim_code(p_code text)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare
  me uuid := (select auth.uid());
  norm text := upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
  c public.secret_codes%rowtype;
  claimed integer;
  left_spins integer;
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
  select * into c from public.secret_codes s
    where replace(s.code, '-', '') = norm and s.shown_at <= now() and s.expires_at > now()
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
  -- The primary key (code_id, viewer_id) decides: only the request that adds the row gets the spin.
  insert into public.code_claims (code_id, viewer_id) values (c.id, me) on conflict do nothing;
  get diagnostics claimed = row_count;
  if claimed = 0 then
    return jsonb_build_object('error', 'already_claimed');
  end if;
  update public.viewers set bonus_spins = bonus_spins + 1 where id = me returning bonus_spins into left_spins;
  return jsonb_build_object('sponsor', c.sponsor, 'bonus_spins', left_spins);
end; $$;

-- OBS: the code with its time on screen; gone once its entries are used up.
drop function if exists public.overlay_code(text);
create function public.overlay_code(p_key text)
returns table(code text, sponsor text, expires_at timestamptz, screen_secs integer)
language plpgsql stable security definer set search_path to '' as $$
begin
  if p_key is null or p_key is distinct from (select decrypted_secret from vault.decrypted_secrets where name = 'overlay_key') then
    return;
  end if;
  return query select c.code, c.sponsor, c.expires_at, c.screen_secs from public.secret_codes c
    where c.shown_at <= now() and c.expires_at > now()
      and (c.max_claims is null or (select count(*) from public.code_claims k where k.code_id = c.id) < c.max_claims)
    order by c.shown_at desc limit 1;
end; $$;
revoke all on function public.overlay_code(text) from public;
grant execute on function public.overlay_code(text) to anon, authenticated;
