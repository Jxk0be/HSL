-- Playoff quarterfinals are best of 5 (owner, Dec 22, 2026; rules 5.3 and 8.2), in the same order as the semifinals:
-- Hardpoint, S&D, Hijack, Hardpoint, S&D. Only brackets made from now on change: a match keeps its own best_of,
-- so Season 1's quarterfinals stay best of 3. The map veto follows by itself (veto_template_for: 'bo5').
create or replace function public.playoff_slots()
returns table(slot text, round smallint, sort smallint, bracket text, name text, home_src text, away_src text, best_of smallint, deadline_key text)
language sql
immutable
set search_path = ''
as $$
  select x.slot, x.round::smallint, x.sort::smallint, x.bracket, x.name, x.home_src, x.away_src, x.best_of::smallint, x.deadline_key
    from (values
      ('QF1', 1, 1, 'main',  'Quarterfinal 1', 'seed:1', 'seed:8', 5, 'R1'),
      ('QF2', 1, 2, 'main',  'Quarterfinal 2', 'seed:4', 'seed:5', 5, 'R1'),
      ('QF3', 1, 3, 'main',  'Quarterfinal 3', 'seed:2', 'seed:7', 5, 'R1'),
      ('QF4', 1, 4, 'main',  'Quarterfinal 4', 'seed:3', 'seed:6', 5, 'R1'),
      ('SF1', 2, 5, 'main',  'Semifinal 1',    'W:QF1',  'W:QF2',  5, 'R2'),
      ('SF2', 2, 6, 'main',  'Semifinal 2',    'W:QF3',  'W:QF4',  5, 'R2'),
      ('F',   3, 7, 'final', 'Final',          'W:SF1',  'W:SF2',  7, 'R3')
    ) as x(slot, round, sort, bracket, name, home_src, away_src, best_of, deadline_key);
$$;

create or replace function public.match_mode_slots(p_match_id uuid)
returns smallint[]
language sql
stable security definer
set search_path = ''
as $$
  select case
    when m.bracket_slot like 'QF%' then (array[1, 3, 2, 1, 3]::smallint[])[1:m.best_of]
    when m.bracket_slot like 'SF%' then array[1, 3, 2, 1, 3]::smallint[]
    when m.stage <> 'playoff' and m.best_of = 5 then array[1, 3, 2, 1, 3]::smallint[]
    when m.bracket_slot = 'F' then array[1, 3, 2, 1, 3, 2, 3]::smallint[]
    else (select array_agg(case when n <= 3 then n end::smallint order by n) from generate_series(1, m.best_of) n)
  end
  from public.matches m
  where m.id = p_match_id;
$$;
