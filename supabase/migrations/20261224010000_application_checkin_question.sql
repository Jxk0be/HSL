-- The check-in question of the team application changed with rule 7.2: in the regular season every player checks
-- in for themselves. '4_players' was the right answer to the old question, so applications already sent (or
-- answered in a draft) keep their score.
create or replace function public.application_quiz_score(p_quiz jsonb)
returns int
language sql
immutable
set search_path = ''
as $$
  select (coalesce(p_quiz ->> 'checkin', '') in ('each_player', '4_players'))::int
       + (coalesce(p_quiz ->> 'late', '') = 'series')::int
       + (coalesce(p_quiz ->> 'forfeits', '') = 'removed')::int;
$$;
