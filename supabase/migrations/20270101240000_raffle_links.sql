-- Raffle prize links (owner, 16 Dec 2026: «make the product names in the Legende raffle links»). A raffle's prize can
-- name several products; each link says which words of the prize it covers: [{"t": "words in the prize", "u": "https://…"}].
-- The site turns those words into links (Tombole card title, «Tombola Legendelor» line). Moderators edit them on
-- /mod → PREMII → Tombole («Linkuri», one per line: words | link).

alter table public.raffles add column if not exists links jsonb not null default '[]'::jsonb;

create or replace function public.mod_raffle_links(p_id bigint, p_links jsonb)
returns void language plpgsql security definer set search_path to '' as $function$
declare
  r public.raffles%rowtype;
  x jsonb;
  t text;
  u text;
  out jsonb := '[]'::jsonb;
begin
  perform private.require_moderator();
  select * into r from public.raffles where id = p_id for update;
  if not found then raise exception 'no_raffle' using errcode = 'P0001'; end if;
  if r.ended_at is not null then raise exception 'raffle_ended' using errcode = 'P0001'; end if;
  if p_links is null or jsonb_typeof(p_links) <> 'array' or jsonb_array_length(p_links) > 6 then
    raise exception 'bad_links' using errcode = 'P0001';
  end if;
  for x in select * from jsonb_array_elements(p_links) loop
    t := btrim(coalesce(x ->> 't', ''));
    u := btrim(coalesce(x ->> 'u', ''));
    if t = '' and u = '' then continue; end if;
    if length(t) not between 1 and 120 or position(t in r.prize) = 0 then raise exception 'bad_link_text' using errcode = 'P0001'; end if;
    if length(u) > 500 or u !~* '^https?://[^\s/$.?#][^\s]*$' then raise exception 'bad_url' using errcode = 'P0001'; end if;
    out := out || jsonb_build_array(jsonb_build_object('t', t, 'u', u));
  end loop;
  update public.raffles set links = out where id = p_id;
end; $function$;
revoke all on function public.mod_raffle_links(bigint, jsonb) from public, anon;
grant execute on function public.mod_raffle_links(bigint, jsonb) to authenticated;

-- Both the public list and /mod carry the links.
do $$
declare
  f text;
  def text;
  a text := '''prize'', r.prize, ''sponsor'', r.sponsor,';
begin
  foreach f in array array['private.raffle_lists_build()', 'public.mod_raffles()'] loop
    def := pg_get_functiondef(f::regprocedure);
    if (length(def) - length(replace(def, a, ''))) / length(a) <> 1 then raise exception '% anchor', f; end if;
    execute replace(def, a, a || ' ''links'', r.links,');
  end loop;
end $$;

-- The Legende raffle's two products (HyperX product pages, same tags as the other outside links).
update public.raffles set links = jsonb_build_array(
    jsonb_build_object('t', 'Microfon HyperX SoloCast 2 Pro',
      'u', 'https://row.hyperx.com/products/hyperx-solocast-2-pro-gaming-usb-condenser-microphone?utm_source=icemanlucky.ro&utm_medium=subathon&utm_campaign=icemaraton'),
    jsonb_build_object('t', 'Căști HyperX Cloud Stinger 3 Wireless',
      'u', 'https://row.hyperx.com/products/hyperx-cloud-stinger-3-wireless-gaming-headset?variant=53257862676845&utm_source=icemanlucky.ro&utm_medium=subathon&utm_campaign=icemaraton'))
  where rule = 'legends' and ended_at is null and links = '[]'::jsonb;

delete from private.public_cache where key = 'raffle_lists';
