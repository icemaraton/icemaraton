-- Reopen an ended raffle for another draw (owner, 19 Dec 2026): a winner who doesn't answer or is
-- disqualified gets replaced. «Încheie tombola» is no longer final: «Redeschide» clears the end,
-- entries stay closed (no new entries, the Twitch reward stays off, the Discord bot stays quiet)
-- and every entry is still there, so «Trage încă un câștigător» draws from the same list (earlier
-- winners excluded unless the raffle allows repeats). A Discord raffle (one winner) may draw again
-- once reopened. Owner: «fail checks so no data is lost for good»: the database itself now refuses
-- to delete a raffle that has entries, tickets, outside chances, Discord posts or draws (was
-- ON DELETE CASCADE; /mod already refused, this closes every other path). Every change stays in
-- the proof log.

alter table public.raffles add column if not exists reopened_at timestamptz;

create or replace function public.mod_raffle_reopen(p_id bigint)
returns void language plpgsql security definer set search_path to '' as $$
declare
  r public.raffles%rowtype;
begin
  perform private.require_moderator();
  select * into r from public.raffles where id = p_id for update;
  if not found then raise exception 'no_raffle' using errcode = 'P0001'; end if;
  if r.ended_at is null then return; end if;
  update public.raffles set ended_at = null, reopened_at = now(),
                            entries_closed_at = coalesce(entries_closed_at, r.ended_at)
    where id = p_id;
end; $$;
revoke all on function public.mod_raffle_reopen(bigint) from public, anon;
grant execute on function public.mod_raffle_reopen(bigint) to authenticated;

-- Discord raffles keep one winner, unless reopened to replace one.
create or replace function private.raffle_discord_one_winner()
returns trigger language plpgsql security definer set search_path to '' as $$
begin
  if exists (select 1 from public.raffles r where r.id = new.raffle_id and r.rule = 'discord' and r.reopened_at is null)
     and exists (select 1 from public.raffle_draws d where d.raffle_id = new.raffle_id) then
    raise exception 'raffle_one_winner' using errcode = 'P0001';
  end if;
  return new;
end; $$;

-- /mod needs reopened_at (exact edit of the current definition; fails loudly if it changed).
do $$
declare
  def text := pg_get_functiondef('public.mod_raffles()'::regprocedure);
  old text := $q$'on_stream', r.on_stream, 'ended_at', r.ended_at,$q$;
begin
  if position(old in def) = 0 then raise exception 'mod_raffles changed: edit by hand'; end if;
  execute replace(def, old, old || $q$ 'reopened_at', r.reopened_at,$q$);
end $$;

-- No cascade: raffle data can't disappear with its raffle.
do $$
declare
  t text;
  c record;
begin
  foreach t in array array['raffle_entries', 'raffle_draws', 'raffle_tickets', 'raffle_manual', 'raffle_discord_posts'] loop
    for c in select con.conname, pg_get_constraintdef(con.oid) def
               from pg_constraint con
              where con.contype = 'f' and con.conrelid = ('public.' || t)::regclass and con.confrelid = 'public.raffles'::regclass
    loop
      execute format('alter table public.%I drop constraint %I', t, c.conname);
      execute format('alter table public.%I add constraint %I %s', t, c.conname,
                     replace(c.def, 'ON DELETE CASCADE', 'ON DELETE RESTRICT'));
    end loop;
  end loop;
end $$;
