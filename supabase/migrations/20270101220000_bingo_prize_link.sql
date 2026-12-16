-- Bingo prize link (owner, 16 Dec 2026): the prize name under the card links to the product page.
-- Moderators set it on /mod → ACTIVITĂȚI → Bingo next to the prize; the site reads it from part 'bingo'.

alter table public.bingo_settings add column if not exists prize_url text;

drop function if exists public.mod_bingo_settings(timestamptz, timestamptz, text, text);
create function public.mod_bingo_settings(p_opens_at timestamptz, p_closes_at timestamptz, p_prize text,
  p_prize_sponsor text default null, p_prize_url text default null)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  cur public.bingo_settings%rowtype;
  u text := nullif(btrim(coalesce(p_prize_url, '')), '');
begin
  perform private.require_moderator();
  select * into cur from public.bingo_settings where id = 1 for update;
  if (p_opens_at is distinct from cur.opens_at or p_closes_at is distinct from cur.closes_at) and private.bingo_dates_final() then
    raise exception 'bingo_ticked' using errcode = 'P0001';
  end if;
  if p_closes_at is not null and (p_opens_at is null or p_closes_at <= p_opens_at) then
    raise exception 'bingo_bad_dates' using errcode = 'P0001';
  end if;
  if u is not null and (length(u) > 500 or u !~* '^https?://[^\s/$.?#][^\s]*$') then
    raise exception 'bad_url' using errcode = 'P0001';
  end if;
  update public.bingo_settings
    set opens_at = p_opens_at,
        closes_at = p_closes_at,
        prize = coalesce(nullif(btrim(p_prize), ''), prize),
        prize_sponsor = left(nullif(btrim(coalesce(p_prize_sponsor, '')), ''), 60),
        -- null = an older caller without the field: keep the link; '' clears it.
        prize_url = case when p_prize_url is null then prize_url else u end
    where id = 1;
end; $function$;

revoke all on function public.mod_bingo_settings(timestamptz, timestamptz, text, text, text) from public, anon;
grant execute on function public.mod_bingo_settings(timestamptz, timestamptz, text, text, text) to authenticated;

-- Part 'bingo' carries the link.
do $$
declare
  def text := pg_get_functiondef('private.compute_part_base(text)'::regprocedure);
  anchor text := E'''prizeSponsor'', (select prize_sponsor from public.bingo_settings where id = 1),\n';
begin
  if (length(def) - length(replace(def, anchor, ''))) / length(anchor) <> 1 then
    raise exception 'compute_part_base anchor not found exactly once';
  end if;
  execute replace(def, anchor, anchor || E'      ''prizeUrl'', (select prize_url from public.bingo_settings where id = 1),\n');
end $$;

update public.bingo_settings
  set prize_url = 'https://row.hyperx.com/products/hyperx-cloud-iii-s-wireless-gaming-headset?variant=53950038638957&utm_source=icemanlucky.ro&utm_medium=subathon&utm_campaign=icemaraton'
  where id = 1 and prize_url is null;

select private.refresh_parts(array['bingo']);
