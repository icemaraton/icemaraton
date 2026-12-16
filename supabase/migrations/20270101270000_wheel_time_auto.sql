-- Wheel time slices add their time by themselves (owner, 16 Dec 2026: «the +1 minute la timp should be added
-- automatically»). A slice whose label starts with «+N min» (same rule as the site's «Timp pe cronometru» group) adds
-- N minutes to the clock at the spin, as an event of kind 'wheel' (ticker: «<viewer> la roată +1:00»). Like a
-- moderator's +min it is never doubled by Ora dublă, and the clock's rules still apply (nothing after zero). The spin
-- is marked given at once, so it never waits in «De dat»; it still shows in «Ultimele premii».

alter table public.events drop constraint events_kind_check;
alter table public.events add constraint events_kind_check
  check (kind = any (array['sub', 'resub', 'gift', 'bits', 'donation', 'manual', 'wheel']));

do $$
declare
  def text := pg_get_functiondef('public.record_event(text,text,text,text,text,text,text,numeric,text,integer)'::regprocedure);
  a1 text := 'if p_kind = ''manual'' then';
  a2 text := 'p_kind <> ''manual'' and now() >= t.double_from';
begin
  if (length(def) - length(replace(def, a1, ''))) / length(a1) <> 1 then raise exception 'record_event anchor 1'; end if;
  if (length(def) - length(replace(def, a2, ''))) / length(a2) <> 1 then raise exception 'record_event anchor 2'; end if;
  def := replace(def, a1, 'if p_kind in (''manual'', ''wheel'') then');
  def := replace(def, a2, 'p_kind not in (''manual'', ''wheel'') and now() >= t.double_from');
  execute def;
end $$;

do $$
declare
  def text := pg_get_functiondef('public.spin()'::regprocedure);
  a1 text := '  new_id        bigint;';
  a2 text := '  if use_bonus then
    update public.viewers set bonus_spins = bonus_spins - 1 where id = me.id;
  end if;';
  a3 text := 'p.is_win and p.raffle_id is null, p.raffle_id)
    returning id into new_id;';
begin
  if (length(def) - length(replace(def, a1, ''))) / length(a1) <> 1 then raise exception 'spin anchor 1'; end if;
  if (length(def) - length(replace(def, a2, ''))) / length(a2) <> 1 then raise exception 'spin anchor 2'; end if;
  if (length(def) - length(replace(def, a3, ''))) / length(a3) <> 1 then raise exception 'spin anchor 3'; end if;
  def := replace(def, a1, a1 || E'\n  mins          integer;');
  def := replace(def, a2, a2 || E'\n  -- A time slice («+N min…») adds its minutes at once (owner, 16 Dec 2026).\n  if p.is_win and p.raffle_id is null then\n    mins := coalesce((regexp_match(coalesce(p.short_label, ''''), ''^\\+\\s*(\\d+)\\s*min'', ''i''))[1],\n                     (regexp_match(coalesce(p.full_label, ''''), ''^\\+\\s*(\\d+)\\s*min'', ''i''))[1])::integer;\n  end if;');
  def := replace(def, 'insert into public.spins (twitch_id, user_login, prize_position, bonus, prize_label, prize_sponsor, prize_is_win, raffle_id)',
                      'insert into public.spins (twitch_id, user_login, prize_position, bonus, prize_label, prize_sponsor, prize_is_win, raffle_id, fulfilled_at)');
  def := replace(def, a3, 'p.is_win and p.raffle_id is null, p.raffle_id, case when mins > 0 then now() end)
    returning id into new_id;
  if mins > 0 then
    perform public.record_event(''manual'', ''wheel'', ''spin:'' || new_id, me.twitch_id, me.login,
      coalesce(me.display_name, me.login), null, 1, null, mins * 60);
  end if;');
  execute def;
end $$;
