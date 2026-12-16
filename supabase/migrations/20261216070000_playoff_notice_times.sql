-- Playoff notices show the team's own match time. "You're in the playoffs" used the playoff night
-- (Dec 19, 8:30 PM) even for a quarterfinal the teams moved earlier (rule 6.8); now it shows (and
-- links to) the team's quarterfinal, and every pass keeps seeded and semifinal/final notices in step
-- when a match moves. Notices already sent are corrected by the first pass (read state kept).

/** A team's quarterfinal in a season's bracket: id and time (null while not agreed). */
create function public.notice_quarterfinal(p_season uuid, p_team uuid)
returns table (id uuid, at timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
  select m.id, case when m.time_tbd then null else m.scheduled_at end
    from public.matches m
   where m.season_id = p_season and m.stage = 'playoff' and m.bracket_slot in ('QF1', 'QF2', 'QF3', 'QF4')
     and m.status <> 'cancelled' and p_team in (m.home_team_id, m.away_team_id)
   order by m.created_at desc
   limit 1;
$$;
revoke all on function public.notice_quarterfinal(uuid, uuid) from public, anon, authenticated;

create or replace function public.notifications_tick()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_n integer := 0;
  v_rows integer;
  r record;
  b record;
  i integer;
  v_kind text;
  v_champ uuid;
begin
  -- Reminders: matches with an agreed time in the next 24 hours; "within the hour" from 65 minutes.
  -- The time is part of the key, so a moved match is reminded again.
  for r in
    select m.id, m.scheduled_at, m.home_team_id, m.away_team_id, h.tag as htag, a.tag as atag,
           h.logo_url as hlogo, a.logo_url as alogo
      from public.matches m
      join public.teams h on h.id = m.home_team_id
      join public.teams a on a.id = m.away_team_id
     where m.status in ('scheduled', 'checkin_open') and not m.time_tbd
       and m.scheduled_at > now() and m.scheduled_at <= now() + interval '24 hours'
  loop
    v_kind := case when r.scheduled_at <= now() + interval '65 minutes' then '1h' else '24h' end;
    insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url, event_at)
    select u.uid, 'match_reminder',
           format('match:%s:%s:%s', r.id, v_kind, extract(epoch from r.scheduled_at)::bigint),
           case v_kind when '1h' then 'Starting soon: ' else 'Match coming up: ' end || r.htag || ' vs ' || r.atag,
           case v_kind when '1h' then 'Check-in opens 15 minutes before the start.' else 'Your team plays within 24 hours.' end,
           '/matches/' || r.id,
           case when u.team = r.home_team_id then r.hlogo else r.alogo end,
           r.scheduled_at
      from (select x.uid, r.home_team_id as team from public.notice_team_members(r.home_team_id) as x(uid)
            union
            select x.uid, r.away_team_id from public.notice_team_members(r.away_team_id) as x(uid)
            union
            select rr.user_id, rr.team_id from public.roster_requests rr
             where rr.match_id = r.id and rr.type = 'emergency_sub' and rr.status = 'approved') u
    on conflict (user_id, ref_key) do nothing;
    get diagnostics v_rows = row_count;
    v_n := v_n + v_rows;
  end loop;

  -- Playoffs of the running season.
  for b in
    select pb.season_id, pb.seeds, pb.deadlines, s.name as season_name
      from public.playoff_brackets pb
      join public.seasons s on s.id = pb.season_id
     where s.status in ('regular', 'playoffs')
  loop
    -- Seeded: seed i plays seed 9 - i in the quarterfinals. The time is the team's own quarterfinal
    -- (teams can move it, rule 6.8), else the playoff night.
    for i in 1..8 loop
      insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url, event_at)
      select x.uid, 'playoff_seeded', 'playoffs:' || b.season_id || ':seeded',
             'You''re in the playoffs',
             format('%s is seed %s. Quarterfinal vs %s.', t.tag, i, o.tag),
             coalesce('/matches/' || qf.id, '/playoffs'), t.logo_url,
             coalesce(qf.at, (b.deadlines ->> 'start')::timestamptz)
        from public.teams t
        join public.teams o on o.id = b.seeds[9 - i]
        left join lateral public.notice_quarterfinal(b.season_id, t.id) qf on true
        cross join lateral public.notice_team_members(t.id) as x(uid)
       where t.id = b.seeds[i]
      on conflict (user_id, ref_key) do nothing;
      get diagnostics v_rows = row_count;
      v_n := v_n + v_rows;

      -- Already told: keep the time and link right when the quarterfinal moves (stays read or unread).
      update public.notifications n
         set event_at = coalesce(qf.at, (b.deadlines ->> 'start')::timestamptz),
             link = coalesce('/matches/' || qf.id, '/playoffs')
        from public.notice_quarterfinal(b.season_id, b.seeds[i]) qf
       where n.kind = 'playoff_seeded' and n.ref_key = 'playoffs:' || b.season_id || ':seeded'
         and n.user_id in (select public.notice_team_members(b.seeds[i]))
         and (n.event_at is distinct from coalesce(qf.at, (b.deadlines ->> 'start')::timestamptz)
              or n.link is distinct from coalesce('/matches/' || qf.id, '/playoffs'));
    end loop;

    -- Through to a semifinal or the final.
    insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url, event_at)
    select x.uid, 'playoff_match', 'pmatch:' || m.id,
           case when m.bracket_slot = 'F' then 'Final: ' else 'Semifinal: ' end || h.tag || ' vs ' || a.tag,
           format('Your team advanced. Best of %s.', m.best_of),
           '/matches/' || m.id,
           case when side.team = m.home_team_id then h.logo_url else a.logo_url end,
           case when m.time_tbd then null else m.scheduled_at end
      from public.matches m
      join public.teams h on h.id = m.home_team_id
      join public.teams a on a.id = m.away_team_id
      cross join lateral (values (m.home_team_id), (m.away_team_id)) as side(team)
      cross join lateral public.notice_team_members(side.team) as x(uid)
     where m.season_id = b.season_id and m.stage = 'playoff' and m.bracket_slot in ('SF1', 'SF2', 'F')
       and m.status <> 'cancelled'
    on conflict (user_id, ref_key) do nothing;
    get diagnostics v_rows = row_count;
    v_n := v_n + v_rows;

    -- A semifinal or final that moved: its notices follow.
    update public.notifications n
       set event_at = case when m.time_tbd then null else m.scheduled_at end
      from public.matches m
     where m.season_id = b.season_id and m.stage = 'playoff' and m.bracket_slot in ('SF1', 'SF2', 'F')
       and n.kind = 'playoff_match' and n.ref_key = 'pmatch:' || m.id
       and n.event_at is distinct from (case when m.time_tbd then null else m.scheduled_at end);

    v_champ := public.season_champion(b.season_id);
    if v_champ is not null then
      insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url)
      select x.uid, 'champion', 'champion:' || b.season_id, 'Champions!',
             format('%s won %s. Congratulations.', t.name, b.season_name), '/playoffs', t.logo_url
        from public.teams t
        cross join lateral public.notice_team_members(t.id) as x(uid)
       where t.id = v_champ
      on conflict (user_id, ref_key) do nothing;
      get diagnostics v_rows = row_count;
      v_n := v_n + v_rows;
    end if;
  end loop;

  delete from public.notifications where created_at < now() - interval '90 days';
  return v_n;
end;
$$;

select public.notifications_tick();
