-- The two bundles (pinned 'fixed': Baseus bundle, HyperX bundle) have no outside list (owner, 16 Dec 2026):
-- their entries are channel points and wheel tickets only. Only «Premiul cel mare» keeps the outside list.
do $$
declare f text; d text;
        a text := $a$  if r.ended_at is not null then raise exception 'raffle_ended' using errcode = 'P0001'; end if;$a$;
begin
  foreach f in array array['public.mod_raffle_manual_add(bigint,jsonb,text)', 'public.mod_raffle_manual_step(bigint,text,bigint,integer)'] loop
    d := pg_get_functiondef(f::regprocedure);
    if position(a in d) = 0 then raise exception '% anchor missing', f; end if;
    execute replace(d, a, a || $x$
  if r.pinned = 'fixed' then raise exception 'raffle_no_external' using errcode = 'P0001'; end if;$x$);
  end loop;
end $$;
