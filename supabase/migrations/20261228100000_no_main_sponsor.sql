-- No main sponsor (owner, 11 Dec 2026): two levels only. The tier keys stay, only the names
-- change: 'partner' = Sponsori (top level, under the title), 'supporter' = Parteneri.
-- The placeholder «Sponsor Principal» row (no logo, no link, code ICEMAN10) is removed.

delete from public.sponsors where tier = 'main';
delete from private.known_sponsors where name = 'Sponsor Principal';
drop index if exists public.sponsors_one_main;
alter table public.sponsors drop constraint sponsors_tier_check;
alter table public.sponsors add constraint sponsors_tier_check check (tier in ('partner', 'supporter'));

do $m$
declare
  f text;
  d text;
  pairs text[][] := array[
    array['public.mod_sponsor_save(jsonb)', $a$if t not in ('main', 'partner', 'supporter') then$a$, $b$if t not in ('partner', 'supporter') then$b$],
    array['public.mod_sponsor_save(jsonb)', $a$  if t = 'main' and exists (select 1 from public.sponsors where tier = 'main' and id is distinct from sid) then
    raise exception 'main_exists' using errcode = 'P0001';
  end if;
$a$, ''],
    array['private.sponsors_publish()', $a$case s.tier when 'main' then 0 when 'partner' then 1 else 2 end$a$, $b$case s.tier when 'partner' then 0 else 1 end$b$],
    array['public.mod_sponsors()', $a$case s.tier when 'main' then 0 when 'partner' then 1 else 2 end$a$, $b$case s.tier when 'partner' then 0 else 1 end$b$],
    array['public.mod_test_sponsors()', $a$('main', 0, 'Nordhaus PC', '/sponsors/demo/nordhaus-pc.svg', null, 'Sponsor de test: așa arată partenerul principal.',$a$,
                                         $b$('partner', 0, 'Nordhaus PC', '/sponsors/demo/nordhaus-pc.svg', 'Calculatoare', 'Sponsor de test.',$b$]
  ];
  i int;
begin
  for i in 1 .. array_length(pairs, 1) loop
    f := pairs[i][1];
    d := pg_get_functiondef(f::regprocedure);
    if position(pairs[i][2] in d) = 0 then raise exception '%: anchor % not found', f, i; end if;
    execute replace(d, pairs[i][2], pairs[i][3]);
  end loop;
end $m$;

select private.sponsors_publish();
