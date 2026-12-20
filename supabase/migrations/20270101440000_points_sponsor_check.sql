-- Points codes must name a sponsor that has a daily code raffle (20 Dec 2026). The first automatic ASUS code
-- (SCAR, id 32, 8 claims) was saved with «Oferit de: ASUS ROG Elite» while the raffle's sponsor is «ASUS ROG», so
-- private.code_pool (which matches the sponsor name) counted none of its claims. Fix that code and the automatic
-- card's sponsor, and refuse such a name from now on: manual points codes (show_code), the automatic card
-- (mod_auto_code_set, when switched on) and each automatic points code (auto_code_tick: error + Discord alert).
-- Names match the way code_pool does (case and outer spaces ignored).
update public.secret_codes set sponsor = 'ASUS ROG' where id = 32 and sponsor = 'ASUS ROG Elite';
update private.auto_code set sponsor = 'ASUS ROG' where kind = 'points' and sponsor = 'ASUS ROG Elite';

create or replace function private.code_raffle_exists(p_sponsor text)
returns boolean language sql stable set search_path to '' as $$
  select exists (select 1 from public.raffles r
                  where r.rule = 'codes' and r.ended_at is null
                    and lower(btrim(coalesce(r.sponsor, ''))) = lower(btrim(coalesce(p_sponsor, ''))));
$$;

do $$
declare
  def text;
  a text;
  n integer;
begin
  -- show_code: after the «points need a sponsor» check.
  def := pg_get_functiondef('private.show_code(text, integer, text, text, text)'::regprocedure);
  a := 'if p_kind = ''points'' and sp is null then raise exception ''points_need_sponsor'' using errcode = ''P0001''; end if;';
  n := (length(def) - length(replace(def, a, ''))) / length(a);
  if n <> 1 then raise exception 'show_code anchor: %', n; end if;
  execute replace(def, a, a || E'\n  if p_kind = ''points'' and not private.code_raffle_exists(sp) then raise exception ''points_no_raffle'' using errcode = ''P0001''; end if;');

  -- mod_auto_code_set: only when the card is switched on.
  def := pg_get_functiondef('public.mod_auto_code_set(jsonb)'::regprocedure);
  a := 'if v_kind = ''points'' and v_sp is null then raise exception ''points_need_sponsor'' using errcode = ''P0001''; end if;';
  n := (length(def) - length(replace(def, a, ''))) / length(a);
  if n <> 1 then raise exception 'mod_auto_code_set anchor: %', n; end if;
  execute replace(def, a, a || E'\n  if v_kind = ''points'' and v_on and not private.code_raffle_exists(v_sp) then raise exception ''points_no_raffle'' using errcode = ''P0001''; end if;');

  -- auto_code_tick: inside the guarded block, so a bad name becomes last_error + an alert, retried in 10 minutes.
  def := pg_get_functiondef('private.auto_code_tick()'::regprocedure);
  a := 'if a.kind = ''points'' and w is not null then';
  n := (length(def) - length(replace(def, a, ''))) / length(a);
  if n <> 1 then raise exception 'auto_code_tick anchor: %', n; end if;
  execute replace(def, a, 'if a.kind = ''points'' and not private.code_raffle_exists(a.sponsor) then
        raise exception ''points_no_raffle'' using errcode = ''P0001'';
      end if;
      ' || a);
end $$;
