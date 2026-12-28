-- Wheel: 24 hours between a viewer's watch-time spins (owner, 28 Dec 2026; was 12: «it's too often»).
-- Applies from each viewer's next spin: a spin already waiting stays, and whoever is inside their 12 hours
-- keeps the time the site already showed them (private.wheel_cycle isn't touched).
-- Unchanged: at least 2 hours in chat since the last spin, one held at most, bonus spins on top.
create or replace function private.spin_cycle() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if not new.bonus and new.twitch_id is not null then
    insert into private.wheel_cycle as c (twitch_id, minutes, next_at) values (new.twitch_id, 0, new.created_at + interval '24 hours')
      on conflict (twitch_id) do update set minutes = 0, next_at = excluded.next_at;
  end if;
  return null;
end; $$;
