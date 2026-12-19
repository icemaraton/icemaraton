-- Twitch-only accounts (security review, 19 Dec 2026).
--
-- A viewer's login (and so moderator and streamer rights, which go by login) was copied from the new
-- account's user metadata. Email sign-up is switched on in Supabase Auth and lets the person choose that
-- metadata, and logins are not unique: anyone could have signed up by email as «icemanlucky» and got full
-- control. Nobody did (all accounts are Twitch). Now only accounts created through Twitch get a viewer
-- row, and moderator/streamer checks also require a Twitch account. Also: the API roles lose the write
-- grants on public.sponsors (RLS already blocked them; sponsors are written by mod_sponsor_save only).

create or replace function private.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  meta  jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  login text := lower(coalesce(meta ->> 'nickname', meta ->> 'preferred_username', meta ->> 'user_name', meta ->> 'name'));
  mods  text[];
begin
  -- app_metadata is set by Supabase, never by the user: only Twitch sign-ins become viewers.
  if coalesce(new.raw_app_meta_data ->> 'provider', '') <> 'twitch' then
    return new;
  end if;
  select s.moderator_logins into mods from private.settings s where s.id = 1;
  insert into public.viewers (id, twitch_id, login, display_name, is_moderator)
  values (
    new.id,
    coalesce(meta ->> 'provider_id', meta ->> 'sub'),
    login,
    coalesce(meta ->> 'full_name', meta ->> 'name', meta ->> 'nickname'),
    coalesce(login = any (coalesce(mods, '{}'::text[])), false)
  )
  on conflict do nothing;
  return new;
end;
$function$;

-- Is the caller signed in through Twitch?
create or replace function private.is_twitch_user()
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
  select coalesce((select u.raw_app_meta_data ->> 'provider' = 'twitch' from auth.users u where u.id = (select auth.uid())), false);
$function$;

create or replace function public.is_moderator()
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
  select coalesce((select v.is_moderator from public.viewers v where v.id = (select auth.uid())), false)
         and private.is_twitch_user();
$function$;

create or replace function private.is_broadcaster()
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
  select coalesce((
    select lower(v.login) = lower(btrim(s.broadcaster_login))
    from public.viewers v, private.settings s
    where v.id = (select auth.uid()) and s.id = 1), false)
    and private.is_twitch_user();
$function$;

revoke insert, update, delete, truncate on public.sponsors from anon, authenticated;
