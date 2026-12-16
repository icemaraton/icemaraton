-- Fixed raffles (owner, 16 Dec 2026): the three raffles set up before the marathon can't be deleted on /mod,
-- and the big one (ASUS ROG) stands out. 'main' = the big raffle, 'fixed' = the other preset ones.
-- They can still be edited, drawn and ended («Încheie tombola») like any raffle.
alter table public.raffles add column pinned text check (pinned in ('main', 'fixed'));
update public.raffles set pinned = 'main' where id = 18;          -- Premiul cel mare (ASUS ROG)
update public.raffles set pinned = 'fixed' where id in (19, 20);  -- Baseus bundle, HyperX bundle

do $$
declare d text := pg_get_functiondef('public.mod_raffle_delete(bigint)'::regprocedure);
        a text := $a$  perform private.require_moderator();$a$;
begin
  if position(a in d) = 0 then raise exception 'mod_raffle_delete anchor missing'; end if;
  execute replace(d, a, a || $x$
  if exists (select 1 from public.raffles r where r.id = p_id and r.pinned is not null) then
    raise exception 'raffle_fixed' using errcode = 'P0001';
  end if;$x$);
end $$;

do $$
declare d text := pg_get_functiondef('public.mod_raffles()'::regprocedure);
        a text := $a$'id', r.id, 'prize', r.prize,$a$;
begin
  if position(a in d) = 0 then raise exception 'mod_raffles anchor missing'; end if;
  execute replace(d, a, $x$'id', r.id, 'pinned', r.pinned, 'prize', r.prize,$x$);
end $$;
