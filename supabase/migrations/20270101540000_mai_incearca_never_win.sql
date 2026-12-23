-- «Mai încearcă» can't be a win (the 20 Dec 2026 fix was undone on 22 Dec, 22:38: «câștig» was ticked again when the wheel was
-- saved on /mod, so every landing on it went back to De dat / De făcut). The database now keeps it off whatever is saved.
create or replace function private.prize_try_again() returns trigger language plpgsql set search_path to '' as $$
begin
  if new.short_label ~* '^\s*mai\s+[îi]ncearc' or new.full_label ~* '^\s*mai\s+[îi]ncearc' then new.is_win := false; end if;
  return new;
end $$;
revoke all on function private.prize_try_again() from public, anon, authenticated;
drop trigger if exists prize_try_again on public.prizes;
create trigger prize_try_again before insert or update on public.prizes for each row execute function private.prize_try_again();
update public.prizes set is_win = false where short_label ~* '^\s*mai\s+[îi]ncearc' and is_win;
-- The ones still waiting leave De dat; the ones already marked «Dat» stay as they are.
update public.spins set prize_is_win = false where prize_label ~* '^\s*mai\s+[îi]ncearc' and prize_is_win and fulfilled_at is null;
