-- Site notices for match times: a team proposes a time (the other team's captain and co-captain
-- are told), the other team declines it (the proposing team's captains), a time is agreed (both
-- rosters and approved emergency subs, "Match time set"), and League Staff set a time on the
-- Scheduling desk (the same notice, from notifications_tick). Not DMed (notice_dm_kind leaves them
-- out). The trigger is on match_time_proposals, never matches, and can't break scheduling: any
-- error in it is swallowed with a warning.

alter table public.notifications drop constraint notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check check (kind in (
  'comment_reply', 'comment_mention', 'match_reminder', 'playoff_seeded', 'playoff_match', 'champion',
  'match_time_proposed', 'match_time_declined', 'match_time_set'));

/** A team's captain and co-captain. */
create function public.notice_team_captains(p_team uuid)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select u from public.teams t, unnest(array[t.captain_id, t.co_captain_id]) as u
   where t.id = p_team and u is not null;
$$;
revoke all on function public.notice_team_captains(uuid) from public, anon, authenticated;

/** "Match time set" for both rosters and approved emergency subs, once per match and time. */
create function public.notice_match_time_set(p_match uuid, p_body text)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_rows integer;
begin
  insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url, event_at)
  select u.uid, 'match_time_set',
         format('mtime:%s:%s', m.id, extract(epoch from m.scheduled_at)::bigint),
         'Match time set: ' || h.tag || ' vs ' || a.tag, p_body, '/matches/' || m.id,
         case when u.team = m.home_team_id then h.logo_url else a.logo_url end, m.scheduled_at
    from public.matches m
    join public.teams h on h.id = m.home_team_id
    join public.teams a on a.id = m.away_team_id
    cross join lateral (
      select x.uid, m.home_team_id as team from public.notice_team_members(m.home_team_id) as x(uid)
      union
      select x.uid, m.away_team_id from public.notice_team_members(m.away_team_id) as x(uid)
      union
      select rr.user_id, rr.team_id from public.roster_requests rr
       where rr.match_id = m.id and rr.type = 'emergency_sub' and rr.status = 'approved') u
   where m.id = p_match and not m.time_tbd and m.status in ('scheduled', 'checkin_open')
  on conflict (user_id, ref_key) do nothing;
  get diagnostics v_rows = row_count;
  return v_rows;
end;
$$;
revoke all on function public.notice_match_time_set(uuid, text) from public, anon, authenticated;

create function public.match_time_proposals_notify()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  m record;
  v_other uuid;
  v_link text;
begin
  select mt.id, mt.home_team_id, mt.away_team_id, h.tag as htag, a.tag as atag, h.logo_url as hlogo, a.logo_url as alogo
    into m
    from public.matches mt
    join public.teams h on h.id = mt.home_team_id
    join public.teams a on a.id = mt.away_team_id
   where mt.id = new.match_id;
  if m.id is null then
    return null;
  end if;
  v_other := case when new.team_id = m.home_team_id then m.away_team_id else m.home_team_id end;
  v_link := '/matches/' || m.id || '#match-time';

  if tg_op = 'INSERT' and new.status = 'pending' then
    -- A counter-proposal replaces the old one in the same transaction: drop the "declined" notice
    -- that just went out, this one says it.
    delete from public.notifications n
     where n.kind = 'match_time_declined' and n.link = v_link and n.created_at = now();
    insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url, event_at)
    select x.uid, 'match_time_proposed', 'mprop:' || new.id,
           (case when new.team_id = m.home_team_id then m.htag else m.atag end) || ' proposed a time: ' || m.htag || ' vs ' || m.atag,
           'Accept or decline it on the match page.', v_link,
           case when new.team_id = m.home_team_id then m.hlogo else m.alogo end, new.proposed_at
      from public.notice_team_captains(v_other) as x(uid)
    on conflict (user_id, ref_key) do nothing;
    return null;
  end if;

  if tg_op = 'UPDATE' and old.status = 'pending' and new.status <> 'pending' then
    -- Answered or gone: the proposal notice has nothing left to do.
    update public.notifications set read_at = now() where ref_key = 'mprop:' || new.id and read_at is null;
    if new.status = 'accepted' then
      perform public.notice_match_time_set(new.match_id,
        (case when v_other = m.home_team_id then m.htag else m.atag end) || ' accepted the time.');
    elsif new.status = 'declined' then
      insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url, event_at)
      select x.uid, 'match_time_declined', 'mprop:' || new.id || ':declined',
             (case when v_other = m.home_team_id then m.htag else m.atag end) || ' declined your time: ' || m.htag || ' vs ' || m.atag,
             'Propose another time on the match page.', v_link,
             case when v_other = m.home_team_id then m.hlogo else m.alogo end, new.proposed_at
        from public.notice_team_captains(new.team_id) as x(uid)
      on conflict (user_id, ref_key) do nothing;
    end if;
  end if;
  return null;
exception when others then
  raise warning 'match_time_proposals_notify: %', sqlerrm;
  return null;
end;
$$;
revoke all on function public.match_time_proposals_notify() from public, anon, authenticated;
-- AFTER and named to sort last: it only reads what the scheduling functions already wrote.
create trigger zz_match_time_proposals_notify after insert or update of status on public.match_time_proposals
  for each row execute function public.match_time_proposals_notify();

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

  -- Times League Staff set on the Scheduling desk (the outbox keeps them): both rosters. Same key as
  -- a time the teams agreed, so nobody hears twice.
  for r in
    select distinct on (m.id, (o.payload ->> 'at')::timestamptz) m.id, (o.payload ->> 'at')::timestamptz as at
      from public.notifications_outbox o
      join public.matches m on m.id = (o.payload ->> 'match_id')::uuid
     where o.type = 'match_staff_action' and o.payload ->> 'action' = 'time_set'
       and o.created_at > now() - interval '1 hour'
       and m.scheduled_at = (o.payload ->> 'at')::timestamptz and not m.time_tbd
  loop
    v_n := v_n + public.notice_match_time_set(r.id, 'League Staff set the time.');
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
