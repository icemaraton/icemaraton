-- TipeeeStream donations every 10 seconds instead of 15 (owner, 16 Dec 2026: «to be more live»).
-- Subs and bits don't wait on any timer: Twitch sends them the moment they happen (EventSub).
-- ~8,640 Edge Function calls a day instead of ~5,760; the poll keeps its read position, so nothing is counted twice.
select cron.alter_job((select jobid from cron.job where jobname = 'icemaraton-tipeee'), schedule := '10 seconds');
