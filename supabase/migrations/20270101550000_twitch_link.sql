-- /mod's «Subs și biți» asked «how long since the last sub», so every quiet stretch looked like an outage (owner, 21 and
-- 23 Dec 2026; gaps of 5–11 h are normal). Now watch-time (every 5 min) asks Twitch which EventSub webhooks are on and
-- saves the ones that aren't; mod_health() sends that.
create table if not exists private.twitch_link (
  id integer primary key default 1 check (id = 1),
  checked_at timestamptz not null,
  missing text[] not null default '{}'
);
alter table private.twitch_link enable row level security;
revoke all on private.twitch_link from public, anon, authenticated;

create or replace function public.save_twitch_link(p_missing text[]) returns void
language sql security definer set search_path to '' as $$
  insert into private.twitch_link (id, checked_at, missing) values (1, now(), coalesce(p_missing, '{}'))
  on conflict (id) do update set checked_at = excluded.checked_at, missing = excluded.missing;
$$;
revoke all on function public.save_twitch_link(text[]) from public, anon, authenticated;
grant execute on function public.save_twitch_link(text[]) to service_role;

do $$
declare d text; a text := '''twitch'', (select jsonb_build_object(''lastEvent'', max(created_at)) from public.events where source = ''twitch'')';
begin
  d := pg_get_functiondef('public.mod_health'::regproc);
  if position(a in d) = 0 then raise exception 'mod_health: twitch text not found'; end if;
  execute replace(d, a, '''twitch'', (select jsonb_build_object(''lastEvent'', max(created_at)) from public.events where source = ''twitch'')
      || jsonb_build_object(''link'', (select jsonb_build_object(''checkedAt'', checked_at, ''missing'', to_jsonb(missing)) from private.twitch_link where id = 1))');
end $$;
