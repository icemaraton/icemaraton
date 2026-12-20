-- The site's line under the code box says «Ai N intrări la tombola ASUS ROG.» (owner, 20 Dec 2026: was «Ai N puncte»),
-- so my_state's codePoints counts what the daily code raffle counts: «puncte» codes of that sponsor claimed since the
-- sponsor's raffle was last drawn (private.code_pool). Before, it counted every claim ever.
do $$
declare
  def text := pg_get_functiondef('public.my_state(integer)'::regprocedure);
  a text := 'where k.viewer_id = v.id and s.kind = ''points'' group by s.sponsor';
  n integer := (length(def) - length(replace(def, a, ''))) / length(a);
begin
  if n <> 1 then raise exception 'my_state anchor: %', n; end if;
  execute replace(def, a, 'where k.viewer_id = v.id and s.kind = ''points''
              and k.claimed_at > coalesce((select max(d.drawn_at) from public.raffle_draws d join public.raffles r on r.id = d.raffle_id
                                            where r.rule = ''codes'' and lower(btrim(coalesce(r.sponsor, ''''))) = lower(btrim(coalesce(s.sponsor, '''')))),
                                          ''-infinity''::timestamptz)
            group by s.sponsor');
end $$;
