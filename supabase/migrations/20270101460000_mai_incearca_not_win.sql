-- «Mai încearcă» is not a prize (owner, 20 Dec 2026: «it's silly to mark it by the mod… extra useless work»).
-- The slice had «câștig» ticked, so every landing on it went to /mod → De dat. Untick it (a moderator can do the same on
-- ACTIVITĂȚI → Roata) and take the ones still waiting off De dat; the proof log records the change.
update public.prizes set is_win = false where short_label = 'Mai încearcă' and is_win;
update public.spins set prize_is_win = false where prize_label = 'Mai încearcă' and prize_is_win and fulfilled_at is null;
