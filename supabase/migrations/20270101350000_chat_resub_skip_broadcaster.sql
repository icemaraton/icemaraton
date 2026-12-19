-- The streamer's own chat badge is never a resub (19 Dec 2026). Twitch gives every streamer a free
-- Tier 3 sub to his own channel, so his badge shows months like a paying viewer's; at the start the
-- badge reader counted it (+18 min, «icemanlucky» Tier 3 resub). chat_sub_months now answers 'same'
-- for the broadcaster login, so nothing is recorded for him, today or when his badge moves on.
create or replace function public.chat_sub_months(p_user_id text, p_login text, p_months integer)
returns text
language plpgsql
security definer
set search_path to ''
as $function$
declare
  s private.sub_months%rowtype;
  t public.timer%rowtype;
begin
  if p_user_id is null or p_months is null or p_months < 1 then
    return 'same';
  end if;

  -- The streamer: his own badge, never a paid resub.
  if lower(btrim(coalesce(p_login, ''))) = (select lower(btrim(st.broadcaster_login)) from private.settings st where st.id = 1) then
    return 'same';
  end if;

  select * into s from private.sub_months where twitch_id = p_user_id for update;
  if not found then
    insert into private.sub_months (twitch_id, login, months, credited_months)
    values (p_user_id, lower(p_login), p_months, p_months - 1)
    on conflict (twitch_id) do nothing;
    return 'baseline';
  end if;

  if p_months <= s.months then
    return 'same';
  end if;

  update private.sub_months
    set months = p_months, login = coalesce(lower(p_login), login), updated_at = now()
    where twitch_id = p_user_id;

  if s.skip_next then
    update private.sub_months set skip_next = false, credited_months = greatest(credited_months, p_months)
      where twitch_id = p_user_id;
    return 'skipped';
  end if;

  if s.credited_months >= p_months then
    return 'skipped';
  end if;

  select * into t from public.timer where id = 1;
  if t.status <> 'live' then
    update private.sub_months set credited_months = p_months where twitch_id = p_user_id;
    return 'skipped';
  end if;

  update private.sub_months set credited_months = p_months where twitch_id = p_user_id;
  return 'credit';
end;
$function$;
