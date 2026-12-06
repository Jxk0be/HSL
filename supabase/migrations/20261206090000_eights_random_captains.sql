-- 8s: Captains are two random players (not the two highest-rated), and the team & mode vote lasts
-- 30 seconds instead of 2 minutes (owner decision, Dec 6, 2026). The lower-rated of the two captains
-- still picks first (Team A); a timed-out pick still takes the highest-rated player left.

create or replace function public.eights_vote_seconds() returns integer language sql immutable set search_path = '' as $$ select 30 $$;
revoke all on function public.eights_vote_seconds() from public, anon, authenticated;

-- Sets the teams (balanced / random) or the two captains (captains: the draft starts).
create or replace function public.eights_form_teams(p_match_id uuid, p_method text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ids uuid[];
  v_ratings integer[];
  v_mask integer;
  v_flip boolean := random() < 0.5;
  i integer;
begin
  if p_method = 'balanced' then
    select array_agg(ep.user_id order by ep.user_id),
           array_agg(coalesce(r.rating, public.eights_start_rating()) order by ep.user_id)
      into v_ids, v_ratings
      from public.eights_players ep
      left join public.eights_ratings r on r.user_id = ep.user_id
     where ep.match_id = p_match_id;
    v_mask := public.eights_best_split(v_ratings);
    for i in 1..8 loop
      update public.eights_players
         set team = case when (((v_mask >> (i - 1)) & 1) = 1) <> v_flip then 'a' else 'b' end
       where match_id = p_match_id and user_id = v_ids[i];
    end loop;
  elsif p_method = 'random' then
    with shuffled as (
      select user_id, row_number() over (order by random()) as n
        from public.eights_players where match_id = p_match_id
    )
    update public.eights_players ep
       set team = case when s.n <= 4 then 'a' else 'b' end
      from shuffled s
     where ep.match_id = p_match_id and ep.user_id = s.user_id;
  elsif p_method = 'captains' then
    -- Two random players; [1] = the higher-rated (random among ties), [2] = the other, who picks first (Team A).
    select array_agg(user_id order by rating desc, rnd)
      into v_ids
      from (
        select ep.user_id, coalesce(r.rating, public.eights_start_rating()) as rating, random() as rnd
          from public.eights_players ep
          left join public.eights_ratings r on r.user_id = ep.user_id
         where ep.match_id = p_match_id
         order by random()
         limit 2
      ) c;
    update public.eights_players set team = 'a' where match_id = p_match_id and user_id = v_ids[2];
    update public.eights_players set team = 'b' where match_id = p_match_id and user_id = v_ids[1];
    update public.eights_matches
       set captain_a = v_ids[2], captain_b = v_ids[1], pick_number = 0,
           pick_ends_at = now() + make_interval(secs => public.eights_pick_seconds())
     where id = p_match_id;
  else
    raise exception 'Unknown team method %.', p_method using errcode = 'P0001';
  end if;
end;
$$;


-- Existing flows ---------------------------------------------------------------------------------
-- Players join with no team; the vote sets it.
create or replace function public.eights_join(p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count integer;
  v_match uuid;
begin
  -- One queue: serialize joins so two people can't both start a match with the same players.
  perform pg_advisory_xact_lock(hashtext('eights_queue'));

  -- 8s is casual: any account with an Activision ID can play, staff-only included.
  if exists (
    select 1 from public.profiles p
     where p.id = p_user_id and p.banned_until is not null and p.banned_until > now()
  ) then
    raise exception 'You''re banned, so you can''t join 8s right now.' using errcode = 'P0001';
  end if;
  if not exists (
    select 1 from public.profiles p
     where p.id = p_user_id and p.activision_id is not null
  ) then
    raise exception 'Add your Activision ID on the site first (My profile).' using errcode = 'P0001';
  end if;
  if exists (
    select 1 from public.eights_players ep join public.eights_matches m on m.id = ep.match_id
     where ep.user_id = p_user_id and m.status in ('voting', 'drafting', 'live')
  ) then
    raise exception 'You''re in an 8s match that hasn''t been reported yet. Report it first.' using errcode = 'P0001';
  end if;

  -- People who queued and walked away drop off after 2 hours.
  delete from public.eights_queue where joined_at < now() - interval '2 hours';

  insert into public.eights_queue (user_id) values (p_user_id) on conflict (user_id) do nothing;
  if not found then
    return jsonb_build_object('status', 'already', 'count', (select count(*) from public.eights_queue));
  end if;

  select count(*) into v_count from public.eights_queue;
  if v_count < 8 then
    return jsonb_build_object('status', 'queued', 'count', v_count);
  end if;

  insert into public.eights_matches (status, vote_ends_at)
  values ('voting', now() + make_interval(secs => public.eights_vote_seconds()))
  returning id into v_match;

  insert into public.eights_players (match_id, user_id)
  select v_match, user_id from public.eights_queue order by joined_at, user_id limit 8;

  delete from public.eights_queue q using public.eights_players ep
   where ep.match_id = v_match and ep.user_id = q.user_id;

  -- No mode has a map yet: skip the vote (Balanced teams, the players pick the mode).
  if not exists (select 1 from public.eights_vote_modes()) then
    perform public.eights_close_vote(v_match);
  end if;

  return jsonb_build_object('status', 'started', 'count', (select count(*) from public.eights_queue), 'match_id', v_match);

end;
$$;
