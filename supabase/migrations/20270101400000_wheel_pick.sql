-- Wheel «Alege campion» / «Alege linie» (owner, 20 Dec 2026): the winner picks the champion or the line on the site
-- from a fixed League of Legends list (no free text, so no blocked-word list); the pick shows on /mod (De dat, De
-- făcut) and under «Urmează» on the «Camera de control» box, until a moderator presses «Dat». The viewer can
-- change it until then. Lists: src/data/lol.ts (Riot Data Dragon 16.24.1), same names here.
create table if not exists private.pick_options (
  kind text not null check (kind in ('champion', 'line')),
  name text not null,
  primary key (kind, name)
);
insert into private.pick_options (kind, name) values
  ('line', 'Top'),
  ('line', 'Jungle'),
  ('line', 'Mid'),
  ('line', 'ADC'),
  ('line', 'Support'),
  ('champion', 'Aatrox'),
  ('champion', 'Ahri'),
  ('champion', 'Akali'),
  ('champion', 'Akshan'),
  ('champion', 'Alistar'),
  ('champion', 'Ambessa'),
  ('champion', 'Amumu'),
  ('champion', 'Anivia'),
  ('champion', 'Annie'),
  ('champion', 'Aphelios'),
  ('champion', 'Ashe'),
  ('champion', 'Aurelion Sol'),
  ('champion', 'Aurora'),
  ('champion', 'Azir'),
  ('champion', 'Bard'),
  ('champion', 'Bel''Veth'),
  ('champion', 'Blitzcrank'),
  ('champion', 'Brand'),
  ('champion', 'Braum'),
  ('champion', 'Briar'),
  ('champion', 'Caitlyn'),
  ('champion', 'Camille'),
  ('champion', 'Cassiopeia'),
  ('champion', 'Cho''Gath'),
  ('champion', 'Corki'),
  ('champion', 'Darius'),
  ('champion', 'Diana'),
  ('champion', 'Dr. Mundo'),
  ('champion', 'Draven'),
  ('champion', 'Ekko'),
  ('champion', 'Elise'),
  ('champion', 'Evelynn'),
  ('champion', 'Ezreal'),
  ('champion', 'Fiddlesticks'),
  ('champion', 'Fiora'),
  ('champion', 'Fizz'),
  ('champion', 'Galio'),
  ('champion', 'Gangplank'),
  ('champion', 'Garen'),
  ('champion', 'Gnar'),
  ('champion', 'Gragas'),
  ('champion', 'Graves'),
  ('champion', 'Gwen'),
  ('champion', 'Hecarim'),
  ('champion', 'Heimerdinger'),
  ('champion', 'Hwei'),
  ('champion', 'Illaoi'),
  ('champion', 'Irelia'),
  ('champion', 'Ivern'),
  ('champion', 'Janna'),
  ('champion', 'Jarvan IV'),
  ('champion', 'Jax'),
  ('champion', 'Jayce'),
  ('champion', 'Jhin'),
  ('champion', 'Jinx'),
  ('champion', 'K''Sante'),
  ('champion', 'Kai''Sa'),
  ('champion', 'Kalista'),
  ('champion', 'Karma'),
  ('champion', 'Karthus'),
  ('champion', 'Kassadin'),
  ('champion', 'Katarina'),
  ('champion', 'Kayle'),
  ('champion', 'Kayn'),
  ('champion', 'Kennen'),
  ('champion', 'Kha''Zix'),
  ('champion', 'Kindred'),
  ('champion', 'Kled'),
  ('champion', 'Kog''Maw'),
  ('champion', 'LeBlanc'),
  ('champion', 'Lee Sin'),
  ('champion', 'Leona'),
  ('champion', 'Lillia'),
  ('champion', 'Lissandra'),
  ('champion', 'Locke'),
  ('champion', 'Lucian'),
  ('champion', 'Lulu'),
  ('champion', 'Lux'),
  ('champion', 'Malphite'),
  ('champion', 'Malzahar'),
  ('champion', 'Maokai'),
  ('champion', 'Master Yi'),
  ('champion', 'Mel'),
  ('champion', 'Milio'),
  ('champion', 'Miss Fortune'),
  ('champion', 'Mordekaiser'),
  ('champion', 'Morgana'),
  ('champion', 'Naafiri'),
  ('champion', 'Nami'),
  ('champion', 'Nasus'),
  ('champion', 'Nautilus'),
  ('champion', 'Neeko'),
  ('champion', 'Nidalee'),
  ('champion', 'Nilah'),
  ('champion', 'Nocturne'),
  ('champion', 'Nunu & Willump'),
  ('champion', 'Olaf'),
  ('champion', 'Orianna'),
  ('champion', 'Ornn'),
  ('champion', 'Pantheon'),
  ('champion', 'Poppy'),
  ('champion', 'Pyke'),
  ('champion', 'Qiyana'),
  ('champion', 'Quinn'),
  ('champion', 'Rakan'),
  ('champion', 'Rammus'),
  ('champion', 'Rek''Sai'),
  ('champion', 'Rell'),
  ('champion', 'Renata Glasc'),
  ('champion', 'Renekton'),
  ('champion', 'Rengar'),
  ('champion', 'Riven'),
  ('champion', 'Rumble'),
  ('champion', 'Ryze'),
  ('champion', 'Samira'),
  ('champion', 'Sejuani'),
  ('champion', 'Senna'),
  ('champion', 'Seraphine'),
  ('champion', 'Sett'),
  ('champion', 'Shaco'),
  ('champion', 'Shen'),
  ('champion', 'Shyvana'),
  ('champion', 'Singed'),
  ('champion', 'Sion'),
  ('champion', 'Sivir'),
  ('champion', 'Skarner'),
  ('champion', 'Smolder'),
  ('champion', 'Sona'),
  ('champion', 'Soraka'),
  ('champion', 'Swain'),
  ('champion', 'Sylas'),
  ('champion', 'Syndra'),
  ('champion', 'Tahm Kench'),
  ('champion', 'Taliyah'),
  ('champion', 'Talon'),
  ('champion', 'Taric'),
  ('champion', 'Teemo'),
  ('champion', 'Thresh'),
  ('champion', 'Tristana'),
  ('champion', 'Trundle'),
  ('champion', 'Tryndamere'),
  ('champion', 'Twisted Fate'),
  ('champion', 'Twitch'),
  ('champion', 'Udyr'),
  ('champion', 'Urgot'),
  ('champion', 'Varus'),
  ('champion', 'Vayne'),
  ('champion', 'Veigar'),
  ('champion', 'Vel''Koz'),
  ('champion', 'Vex'),
  ('champion', 'Vi'),
  ('champion', 'Viego'),
  ('champion', 'Viktor'),
  ('champion', 'Vladimir'),
  ('champion', 'Volibear'),
  ('champion', 'Warwick'),
  ('champion', 'Wukong'),
  ('champion', 'Xayah'),
  ('champion', 'Xerath'),
  ('champion', 'Xin Zhao'),
  ('champion', 'Yasuo'),
  ('champion', 'Yone'),
  ('champion', 'Yorick'),
  ('champion', 'Yunara'),
  ('champion', 'Yuumi'),
  ('champion', 'Zaahen'),
  ('champion', 'Zac'),
  ('champion', 'Zed'),
  ('champion', 'Zeri'),
  ('champion', 'Ziggs'),
  ('champion', 'Zilean'),
  ('champion', 'Zoe'),
  ('champion', 'Zyra')
on conflict do nothing;

alter table public.spins add column if not exists pick text check (pick is null or char_length(pick) <= 40);

create or replace function private.pick_kind(p_label text)
returns text language sql immutable set search_path to '' as $$
  select case when p_label ~* 'campion' then 'champion' when p_label ~* 'lini' then 'line' end;
$$;

create or replace function public.wheel_pick(p_spin bigint, p_pick text)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  me public.viewers%rowtype;
  s  public.spins%rowtype;
  k  text;
  n  text;
begin
  select * into me from public.viewers where id = (select auth.uid());
  if not found or me.twitch_id is null then raise exception 'not_logged_in' using errcode = '28000'; end if;
  select * into s from public.spins where id = p_spin and twitch_id = me.twitch_id for update;
  if not found then raise exception 'no_spin' using errcode = 'P0001'; end if;
  k := private.pick_kind(s.prize_label);
  if k is null or not s.prize_is_win then raise exception 'no_pick_needed' using errcode = 'P0001'; end if;
  if s.fulfilled_at is not null then raise exception 'pick_closed' using errcode = 'P0001'; end if;
  select o.name into n from private.pick_options o where o.kind = k and lower(o.name) = lower(btrim(p_pick));
  if n is null then raise exception 'bad_pick' using errcode = 'P0001'; end if;
  update public.spins set pick = n where id = s.id;
end;
$$;
revoke all on function public.wheel_pick(bigint, text) from public, anon;
grant execute on function public.wheel_pick(bigint, text) to authenticated, service_role;

do $$
declare
  def text;
  a text;
begin
  -- my_state: the viewer's own wins that still need a pick (or can still change it).
  a := '''codePoints'', (';
  def := pg_get_functiondef('public.my_state(integer)'::regprocedure);
  if (length(def) - length(replace(def, a, ''))) / length(a) <> 1 then raise exception 'my_state anchor'; end if;
  execute replace(def, a, '''picks'', (
    select jsonb_agg(jsonb_build_object(''id'', s.id, ''kind'', private.pick_kind(s.prize_label), ''label'', s.prize_label, ''pick'', s.pick) order by s.id)
      from public.spins s
      where s.twitch_id = v.twitch_id and s.prize_is_win and s.fulfilled_at is null and private.pick_kind(s.prize_label) is not null),
    ''codePoints'', (');

  -- /mod «De dat»: the pick next to the win.
  a := '''sponsor'', s.prize_sponsor, ''at'', s.created_at)';
  def := pg_get_functiondef('public.mod_prizes_due()'::regprocedure);
  if (length(def) - length(replace(def, a, ''))) / length(a) <> 1 then raise exception 'mod_prizes_due anchor'; end if;
  execute replace(def, a, '''sponsor'', s.prize_sponsor, ''at'', s.created_at, ''pick'', s.pick)');

  -- The 'tasks' part (OBS «Urmează»): wheel wins that need a pick, until «Dat».
  a := '''pending'', (select count(*) from public.donation_task_queue where done_at is null));';
  def := pg_get_functiondef('private.compute_part_v5(text)'::regprocedure);
  if (length(def) - length(replace(def, a, ''))) / length(a) <> 1 then raise exception 'compute_part_v5 anchor'; end if;
  execute replace(def, a, '''pending'', (select count(*) from public.donation_task_queue where done_at is null),
      ''wheel'', coalesce((select jsonb_agg(jsonb_build_object(''id'', w.id, ''title'', w.prize_label,
                           ''name'', coalesce(public.public_name(w.user_login, null), ''Anonim''), ''at'', w.created_at, ''note'', w.pick) order by w.id)
                         from (select * from public.spins s where s.prize_is_win and s.fulfilled_at is null
                                 and private.pick_kind(s.prize_label) is not null order by s.id limit 20) w), ''[]''::jsonb));');
end $$;

drop trigger if exists state_spins_tasks on public.spins;
create trigger state_spins_tasks after insert or delete or update on public.spins
  for each statement execute function private.on_state_change('tasks');

select private.refresh_parts(array['tasks']);
