-- «Donează și alegi» note (owner, 20 Dec 2026): the donor says in chat what they picked (e.g. which champion for
-- «Alege un campion»); a moderator or the streamer writes it on /mod and it shows on the OBS box next to the
-- request. One short line (max 60), editable until «Făcută»; empty clears it.
alter table public.donation_task_queue add column if not exists note text
  check (note is null or char_length(note) <= 60);

create or replace function public.mod_task_note(p_id bigint, p_note text)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  n text := nullif(btrim(regexp_replace(coalesce(p_note, ''), '\s+', ' ', 'g')), '');
begin
  perform private.require_moderator();
  if char_length(n) > 60 then raise exception 'note_too_long' using errcode = 'P0001'; end if;
  update public.donation_task_queue set note = n where id = p_id;
  if not found then raise exception 'no_task' using errcode = 'P0001'; end if;
end;
$$;
revoke all on function public.mod_task_note(bigint, text) from public, anon;
grant execute on function public.mod_task_note(bigint, text) to authenticated, service_role;

-- The 'tasks' part (site, overlay, /mod) carries the note.
do $$
declare
  def text;
  a text := '''at'', q.created_at)';
begin
  def := pg_get_functiondef('private.compute_part_v5(text)'::regprocedure);
  if (length(def) - length(replace(def, a, ''))) / length(a) <> 1 then raise exception 'compute_part_v5 anchor'; end if;
  execute replace(def, a, '''at'', q.created_at, ''note'', q.note)');
end $$;

select private.refresh_parts(array['tasks']);
