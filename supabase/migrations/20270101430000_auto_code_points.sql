-- Automatic secret code for sponsor points too (owner, 20 Dec 2026): besides the «rotire bonus» cycle, a second cycle
-- puts «puncte» codes on stream by itself (ASUS ROG). Each claim of such a code is one chance in that sponsor's daily
-- «codes» raffle («5000 ROG Elite puncte», private.code_pool), as with codes shown by hand. Same settings as the spin
-- cycle, its own word list. Row 1 = spin, row 2 = points.
-- The points words repeat (owner: «should cycle random… until stopped manually»): each code is a random word from the
-- list (not the same as the one before), so the cycle never runs out; each code still closes after Valabil / Câte
-- intrări. A code text may now appear more than once in secret_codes (every claim goes to the code live right now,
-- claim_code picks it by shown_at/expires_at; everything else goes by id), so the unique rule on code is dropped.
alter table public.secret_codes drop constraint if exists secret_codes_code_key;
alter table private.auto_code drop constraint if exists auto_code_id_check;
alter table private.auto_code add constraint auto_code_id_check check (id in (1, 2));
alter table private.auto_code add column if not exists kind text not null default 'spin';
alter table private.auto_code add constraint auto_code_kind_check check (kind in ('spin', 'points'));
alter table private.auto_code add constraint auto_code_kind_key unique (kind);
insert into private.auto_code (id, kind, sponsor) values (2, 'points', 'ASUS ROG') on conflict do nothing;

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
  lbl text;
begin
  select * into t from public.timer where id = 1;
  if t.status <> 'live' or not coalesce(t.stream_online, false)
     or (t.ends_at <= now() and (t.paused_until is null or t.paused_until <= now())) then
    return;   -- due codes wait until the marathon is live and the streamer is on Twitch
  end if;
  for a in select * from private.auto_code where is_on and next_at is not null and next_at <= now() order by next_at, id
           for update skip locked loop
    -- One code on screen at a time (the OBS piece shows the newest), and never over a live code of the same kind.
    continue when exists (select 1 from public.secret_codes c where c.expires_at > now()
                            and (c.kind = a.kind or c.shown_at + make_interval(secs => coalesce(c.screen_secs, 60)) > now()));
    lbl := case a.kind when 'points' then 'puncte' else 'rotire' end;
    begin
      w := null;
      if a.kind = 'points' then
        -- Repeating words: random, not the last one again (unless it is the only one), never a code live right now.
        select x into w from unnest(a.words) x
          where (cardinality(a.words) = 1 or private.code_norm(x) is distinct from (
                   select private.code_norm(s.code) from public.secret_codes s
                    where s.kind = 'points' and s.created_by = 'automat' order by s.id desc limit 1))
            and not exists (select 1 from public.secret_codes s where s.expires_at > now() and private.code_norm(s.code) = private.code_norm(x))
          order by random() limit 1;
      else
        select x into w from unnest(a.words) x
          where not exists (select 1 from public.secret_codes s where private.code_norm(s.code) = private.code_norm(x))
          order by random() limit 1;
        if w is null then
          perform private.alert('autocode_' || a.kind, format('Cod secret automat (%s): nu mai sunt cuvinte noi, codul e la întâmplare. Adăugați cuvinte pe /mod → Programate.', lbl), interval '12 hours');
        end if;
      end if;
      if a.kind = 'points' and w is not null then
        -- show_code refuses a word used before; a repeating word goes in directly (same as show_code otherwise).
        update public.secret_codes set expires_at = now() where expires_at > now() and kind = 'points';
        insert into public.secret_codes (code, sponsor, expires_at, created_by, max_claims, screen_secs, kind)
          values (w, a.sponsor, now() + make_interval(mins => a.valid_minutes), 'automat', a.max_claims, a.screen_secs, 'points')
          returning * into r;
      else
        r := private.show_code(a.sponsor, a.valid_minutes, 'automat', a.kind, w);
        update public.secret_codes set max_claims = a.max_claims, screen_secs = a.screen_secs where id = r.id;
      end if;
      update private.auto_code
        set next_at = now() + private.auto_code_gap(a.min_minutes, a.max_minutes), last_at = now(), last_error = null
        where id = a.id;
    exception when others then
      update private.auto_code set next_at = now() + interval '10 minutes', last_error = left(sqlerrm, 200) where id = a.id;
      perform private.alert('autocode_err_' || a.kind, format('Cod secret automat (%s): eroare (%s). Încerc din nou în 10 minute.', lbl, left(sqlerrm, 120)), interval '1 hour');
    end;
    exit;   -- at most one new code per minute
  end loop;
end;
$$;

create or replace function private.auto_code_json(a private.auto_code)
returns jsonb language sql stable set search_path to '' as $$
  select jsonb_build_object(
    'kind', a.kind, 'on', a.is_on, 'minMinutes', a.min_minutes, 'maxMinutes', a.max_minutes, 'validMinutes', a.valid_minutes,
    'screenSecs', a.screen_secs, 'maxClaims', a.max_claims, 'sponsor', a.sponsor,
    'nextAt', a.next_at, 'lastAt', a.last_at, 'lastError', a.last_error, 'by', a.updated_by,
    'words', coalesce((select jsonb_agg(jsonb_build_object('w', x, 'used', a.kind = 'spin' and
                exists (select 1 from public.secret_codes s where private.code_norm(s.code) = private.code_norm(x))) order by o)
              from unnest(a.words) with ordinality as u (x, o)), '[]'::jsonb));
$$;

-- The spin cycle, as before (for /mod tabs still on the old code).
create or replace function public.mod_auto_code()
returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  perform private.require_moderator();
  return (select private.auto_code_json(a) from private.auto_code a where a.kind = 'spin');
end;
$$;

-- Both cycles: { spin: {...}, points: {...} }.
create or replace function public.mod_auto_codes()
returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  perform private.require_moderator();
  return (select jsonb_object_agg(a.kind, private.auto_code_json(a)) from private.auto_code a);
end;
$$;

-- p.kind: 'spin' (default) or 'points'; the rest as before. Points need a sponsor (whose daily raffle they feed).
create or replace function public.mod_auto_code_set(p jsonb)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  a private.auto_code%rowtype;
  v_kind text := coalesce(nullif(p ->> 'kind', ''), 'spin');
  v_on boolean;
  v_min integer; v_max integer; v_valid integer; v_screen integer; v_claims integer; v_sp text;
  v_words text[];
  x text;
  v_next timestamptz;
begin
  perform private.require_moderator();
  if v_kind not in ('spin', 'points') then raise exception 'bad_kind' using errcode = 'P0001'; end if;
  select * into a from private.auto_code where kind = v_kind for update;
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
  if v_kind = 'points' and v_sp is null then raise exception 'points_need_sponsor' using errcode = 'P0001'; end if;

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
  where id = a.id;
end;
$$;

revoke all on function public.mod_auto_codes() from public, anon;
grant execute on function public.mod_auto_codes() to authenticated, service_role;
revoke all on function private.auto_code_json(private.auto_code) from public, anon, authenticated;
