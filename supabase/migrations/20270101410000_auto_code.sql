-- Automatic secret code (owner, 20 Dec 2026): a «rotire bonus» code on stream by itself, again and again, every
-- random interval (e.g. 4–5 hours). Moderators write the words to use (one per code, never repeated; a random code
-- when the list runs out), how long a code is valid, how long it stays on screen and how many viewers can use it.
-- Only while the marathon is LIVE and the streamer is live on Twitch; a code shown by hand that is still running
-- makes it wait. /mod → ACUM → Programate → Cod secret automat.
create table if not exists private.auto_code (
  id           integer primary key default 1 check (id = 1),
  is_on        boolean not null default false,
  min_minutes  integer not null default 240 check (min_minutes between 30 and 1440),
  max_minutes  integer not null default 300 check (max_minutes between 30 and 1440),
  valid_minutes integer not null default 10 check (valid_minutes between 1 and 60),
  screen_secs  integer not null default 60 check (screen_secs between 10 and 600),
  max_claims   integer check (max_claims is null or max_claims between 1 and 100000),
  sponsor      text check (sponsor is null or char_length(sponsor) <= 60),
  words        text[] not null default '{}',
  next_at      timestamptz,
  last_at      timestamptz,
  last_error   text,
  updated_by   text,
  updated_at   timestamptz not null default now(),
  check (min_minutes <= max_minutes)
);
insert into private.auto_code (id) values (1) on conflict do nothing;

-- A random wait between the two bounds, to the second.
create or replace function private.auto_code_gap(p_min integer, p_max integer)
returns interval language sql volatile set search_path to '' as $$
  select make_interval(secs => p_min * 60 + floor(random() * ((p_max - p_min) * 60 + 1)));
$$;

create or replace function private.auto_code_tick()
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  a private.auto_code%rowtype;
  t public.timer%rowtype;
  w text;
  r public.secret_codes%rowtype;
begin
  select * into a from private.auto_code where id = 1 for update skip locked;
  if not found or not a.is_on or a.next_at is null or a.next_at > now() then return; end if;
  select * into t from public.timer where id = 1;
  if t.status <> 'live' or not coalesce(t.stream_online, false)
     or (t.ends_at <= now() and (t.paused_until is null or t.paused_until <= now())) then
    return;   -- due: shown as soon as the marathon is live and the streamer is on Twitch
  end if;
  if exists (select 1 from public.secret_codes where kind = 'spin' and expires_at > now()) then
    return;   -- a code shown by hand is still running: wait for it
  end if;
  begin
    select x into w from unnest(a.words) x
      where not exists (select 1 from public.secret_codes s where private.code_norm(s.code) = private.code_norm(x))
      order by random() limit 1;
    if w is null then
      perform private.alert('autocode', 'Cod secret automat: nu mai sunt cuvinte noi, codul e la întâmplare. Adăugați cuvinte pe /mod → Programate.', interval '12 hours');
    end if;
    r := private.show_code(a.sponsor, a.valid_minutes, 'automat', 'spin', w);
    update public.secret_codes set max_claims = a.max_claims, screen_secs = a.screen_secs where id = r.id;
    update private.auto_code
      set next_at = now() + private.auto_code_gap(a.min_minutes, a.max_minutes), last_at = now(), last_error = null
      where id = 1;
  exception when others then
    update private.auto_code set next_at = now() + interval '10 minutes', last_error = left(sqlerrm, 200) where id = 1;
    perform private.alert('autocode_err', format('Cod secret automat: eroare (%s). Încerc din nou în 10 minute.', left(sqlerrm, 120)), interval '1 hour');
  end;
end;
$$;

create or replace function public.mod_auto_code()
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  a private.auto_code%rowtype;
begin
  perform private.require_moderator();
  select * into a from private.auto_code where id = 1;
  return jsonb_build_object(
    'on', a.is_on, 'minMinutes', a.min_minutes, 'maxMinutes', a.max_minutes, 'validMinutes', a.valid_minutes,
    'screenSecs', a.screen_secs, 'maxClaims', a.max_claims, 'sponsor', a.sponsor,
    'nextAt', a.next_at, 'lastAt', a.last_at, 'lastError', a.last_error, 'by', a.updated_by,
    'words', coalesce((select jsonb_agg(jsonb_build_object('w', x, 'used',
                exists (select 1 from public.secret_codes s where private.code_norm(s.code) = private.code_norm(x))) order by o)
              from unnest(a.words) with ordinality as u (x, o)), '[]'::jsonb));
end;
$$;

-- p: on, minMinutes, maxMinutes, validMinutes, screenSecs, maxClaims (null = no limit), sponsor, words (text, one per
-- line), now (true = the next code as soon as possible). Keys left out keep their value.
create or replace function public.mod_auto_code_set(p jsonb)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  a private.auto_code%rowtype;
  v_on boolean;
  v_min integer; v_max integer; v_valid integer; v_screen integer; v_claims integer; v_sp text;
  v_words text[];
  x text;
  v_next timestamptz;
begin
  perform private.require_moderator();
  select * into a from private.auto_code where id = 1 for update;
  v_on := coalesce((p ->> 'on')::boolean, a.is_on);
  v_min := coalesce((p ->> 'minMinutes')::integer, a.min_minutes);
  v_max := coalesce((p ->> 'maxMinutes')::integer, a.max_minutes);
  v_valid := coalesce((p ->> 'validMinutes')::integer, a.valid_minutes);
  v_screen := coalesce((p ->> 'screenSecs')::integer, a.screen_secs);
  v_claims := case when p ? 'maxClaims' then nullif((p ->> 'maxClaims')::integer, 0) else a.max_claims end;
  v_sp := case when p ? 'sponsor' then left(nullif(btrim(coalesce(p ->> 'sponsor', '')), ''), 60) else a.sponsor end;
  if v_min not between 30 and 1440 or v_max not between 30 and 1440 or v_min > v_max then
    raise exception 'bad_interval' using errcode = 'P0001';
  end if;
  if v_valid not between 1 and 60 then raise exception 'bad_minutes' using errcode = 'P0001'; end if;
  if v_screen not between 10 and 600 then raise exception 'bad_screen' using errcode = 'P0001'; end if;
  if v_claims is not null and v_claims not between 1 and 100000 then raise exception 'bad_max' using errcode = 'P0001'; end if;

  v_words := a.words;
  if p ? 'words' then
    v_words := '{}';
    for x in select upper(btrim(s)) from regexp_split_to_table(coalesce(p ->> 'words', ''), '[\n,;]+') s loop
      continue when x = '';
      if x !~ '^[A-ZĂÂÎȘȚŞŢ0-9-]+$' or length(private.code_norm(x)) not between 4 and 16 then
        raise exception 'bad_word' using errcode = 'P0001', detail = x;
      end if;
      if not exists (select 1 from unnest(v_words) y where private.code_norm(y) = private.code_norm(x)) then
        v_words := v_words || x;
      end if;
    end loop;
    if coalesce(array_length(v_words, 1), 0) > 300 then raise exception 'too_many_words' using errcode = 'P0001'; end if;
  end if;

  v_next := a.next_at;
  if not v_on then
    v_next := null;
  elsif coalesce((p ->> 'now')::boolean, false) then
    v_next := now();
  elsif not a.is_on or a.next_at is null or v_min <> a.min_minutes or v_max <> a.max_minutes then
    v_next := now() + private.auto_code_gap(v_min, v_max);
  end if;

  update private.auto_code set is_on = v_on, min_minutes = v_min, max_minutes = v_max, valid_minutes = v_valid,
    screen_secs = v_screen, max_claims = v_claims, sponsor = v_sp, words = v_words, next_at = v_next,
    last_error = case when v_on then last_error end, updated_by = private.me_login(), updated_at = now()
  where id = 1;
end;
$$;

revoke all on function public.mod_auto_code() from public, anon;
revoke all on function public.mod_auto_code_set(jsonb) from public, anon;
grant execute on function public.mod_auto_code() to authenticated, service_role;
grant execute on function public.mod_auto_code_set(jsonb) to authenticated, service_role;
revoke all on function private.auto_code_tick() from public, anon, authenticated;

-- Settings, like the manual code's (private.code_settings), stay as they are across «Mod test».
create or replace function private.test_keep()
returns text[] language sql immutable set search_path to '' as $$
  select array['private.test_session', 'private.test_fakes', 'private.state_parts', 'private.tipeee_state',
               'private.settings', 'private.mod_checklist', 'public.viewers', 'private.code_settings', 'private.auto_code'];
$$;

select cron.schedule('icemaraton-auto-code', '* * * * *', 'select private.auto_code_tick()');
