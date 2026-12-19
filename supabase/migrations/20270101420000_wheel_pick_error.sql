-- The wheel pick's «not on the list» error had the same code as bingo's (bad_pick), so the site showed the bingo
-- message. Its own code now: wheel_pick_unknown.
do $$
declare
  def text := pg_get_functiondef('public.wheel_pick(bigint, text)'::regprocedure);
  a text := 'raise exception ''bad_pick''';
begin
  if (length(def) - length(replace(def, a, ''))) / length(a) <> 1 then raise exception 'wheel_pick anchor'; end if;
  execute replace(def, a, 'raise exception ''wheel_pick_unknown''');
end $$;
