-- A channel-points raffle can wait without a cost (migration 20270101100000): the table rule that
-- required one goes; raffles_points_cost_check still keeps a written cost between 1 and 1,000,000.
alter table public.raffles drop constraint if exists raffles_points_cost;
