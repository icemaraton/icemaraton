-- «Vezi oferta …» under each Sponsor logo on the wall (owner, 16 Dec 2026). The old `cta` column (button text, unused
-- since the discount bar went) is back on /mod as «Text sub logo»; up to 40 characters («Verifică oferta HyperX pe Altex»).
do $$
declare
  def text := pg_get_functiondef('public.mod_sponsor_save(jsonb)'::regprocedure);
  a text := 'private.clip(p ->> ''cta'', 30)';
begin
  if (length(def) - length(replace(def, a, ''))) / length(a) <> 1 then raise exception 'mod_sponsor_save anchor'; end if;
  execute replace(def, a, 'private.clip(p ->> ''cta'', 40)');
end $$;

update public.sponsors set cta = case name
    when 'HyperX' then 'Verifică oferta HyperX pe Altex'
    when 'Baseus' then 'Vezi oferta Baseus'
    when 'ASUS ROG' then 'Vezi oferta ASUS ROG' end
  where name in ('HyperX', 'Baseus', 'ASUS ROG') and cta is null;
select private.sponsors_publish();
