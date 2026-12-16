-- Moderators edit the vote's challenges on /mod → ACTIVITĂȚI → Vot → Provocările (owner, 16 Dec 2026):
-- the name, the level, and whether it is in the vote (Scoate / Pune înapoi; nothing is deleted).
-- Done or vetoed challenges stay as they are; only a free one (pool) can be taken out of the vote.
create or replace function public.mod_challenge_edit(p_id integer, p_title text, p_level text, p_votable boolean default true)
returns void language plpgsql security definer set search_path = '' as $$
declare
  t text := left(btrim(coalesce(p_title, '')), 140);
  c public.challenges%rowtype;
begin
  perform private.require_moderator();
  select * into c from public.challenges where id = p_id for update;
  if not found then raise exception 'not_found' using errcode = 'P0001'; end if;
  if c.status not in ('pool', 'in_round', 'scheduled') then raise exception 'challenge_locked' using errcode = 'P0001'; end if;
  if t = '' then raise exception 'challenge_title' using errcode = 'P0001'; end if;
  if p_level not in ('ușor', 'mediu', 'greu') then raise exception 'bad_level' using errcode = 'P0001'; end if;
  if coalesce(p_votable, true) is distinct from c.votable and c.status <> 'pool' then
    raise exception 'challenge_locked' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.challenges x where x.id <> p_id and x.votable and lower(btrim(x.title)) = lower(t)
             and x.status in ('pool', 'in_round', 'scheduled')) then
    raise exception 'challenge_exists' using errcode = 'P0001';
  end if;
  update public.challenges set
    how = case when how = title then t else how end,
    title = t, level = p_level, votable = coalesce(p_votable, true)
  where id = p_id;
end; $$;
revoke all on function public.mod_challenge_edit(integer, text, text, boolean) from public, anon;
grant execute on function public.mod_challenge_edit(integer, text, text, boolean) to authenticated;
