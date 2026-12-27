-- Notes for the streamer in STREAMER → De făcut (owner, 27 Dec 2026). Every moderator sees them; only the
-- broadcaster login can dismiss one (during «Mod test» any moderator, like the other streamer-only actions).
create table private.streamer_notes (
  id          bigint generated always as identity primary key,
  text        text not null check (char_length(text) between 1 and 400),
  created_at  timestamptz not null default now(),
  seen_at     timestamptz,
  seen_by     text
);
alter table private.streamer_notes enable row level security;
revoke all on private.streamer_notes from public, anon, authenticated;

create function public.mod_streamer_notes()
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
begin
  perform private.require_moderator();
  return coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'text', n.text, 'at', n.created_at) order by n.id)
    from private.streamer_notes n where n.seen_at is null), '[]'::jsonb);
end; $$;

create function public.mod_streamer_note_seen(p_id bigint)
returns void
language plpgsql
security definer
set search_path to ''
as $$
begin
  perform private.require_broadcaster();
  update private.streamer_notes set seen_at = now(), seen_by = private.me_login() where id = p_id and seen_at is null;
end; $$;

revoke all on function public.mod_streamer_notes(), public.mod_streamer_note_seen(bigint) from public, anon;
grant execute on function public.mod_streamer_notes(), public.mod_streamer_note_seen(bigint) to authenticated, service_role;
