-- Channel-points raffles stay off stream while entries are open, like the Discord raffle
-- (owner, 14 Dec 2026): the raffle runs the whole marathon, people enter at random times with
-- their points, and the list builds on /mod only. «Trage la sorți» puts it on stream by itself,
-- so the OBS piece «Tragerea la sorți» plays the 3·2·1 and the reel (with everyone, outside-list
-- names included) like the bingo draw.

-- Off stream while entries are open; «Pune pe stream» is refused until then.
create or replace function private.raffle_discord_off_stream()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.rule in ('discord', 'points') and new.entries_closed_at is null and new.ended_at is null and new.on_stream then
    if tg_op = 'UPDATE' and not old.on_stream and old.rule in ('discord', 'points') and old.entries_closed_at is null then
      raise exception 'discord_entries_open' using errcode = 'P0001';
    end if;
    new.on_stream := false;
  end if;
  return new;
end; $$;

-- On stream at the draw (the Discord raffle does the same in on_raffle_discord_draw, with its posts).
create or replace function private.on_raffle_points_draw()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if (select r.rule from public.raffles r where r.id = new.raffle_id) is distinct from 'points' then return new; end if;
  update public.raffles set on_stream = false where on_stream and id <> new.raffle_id;
  update public.raffles set on_stream = true where id = new.raffle_id and not on_stream;
  return new;
end; $$;

drop trigger if exists raffle_points_on_stream on public.raffle_draws;
create trigger raffle_points_on_stream after insert on public.raffle_draws
  for each row execute function private.on_raffle_points_draw();

-- A points raffle already open and on stream goes off stream now.
update public.raffles set on_stream = false
 where rule = 'points' and on_stream and entries_closed_at is null and ended_at is null;
