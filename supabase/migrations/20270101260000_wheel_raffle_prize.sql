-- The wheel's «Premii de la sponsori» list shows what a ticket slice's raffle gives, in brackets (owner, 16 Dec 2026):
-- «Bilet la tombola Baseus bundle (Căști Baseus Bowie H1i + Încărcător Baseus EnerFill FE22 45W)». Part 'prizes'
-- carries the raffle's prize; editing a raffle's prize refreshes the part.
do $$
declare
  def text := pg_get_functiondef('private.compute_part_base(text)'::regprocedure);
  a text := '''isWin'', is_win, ''sponsor'', sponsor) order by position) from public.prizes)';
begin
  if (length(def) - length(replace(def, a, ''))) / length(a) <> 1 then raise exception 'compute_part_base anchor'; end if;
  execute replace(def, a, '''isWin'', is_win, ''sponsor'', sponsor, ''raffle'', (select wr.prize from public.raffles wr where wr.id = prizes.raffle_id)) order by position) from public.prizes)');
end $$;

drop trigger if exists state_raffle_prizes on public.raffles;
create trigger state_raffle_prizes after update of prize or delete on public.raffles
  for each statement execute function private.on_state_change('prizes');

select private.refresh_parts(array['prizes']);
