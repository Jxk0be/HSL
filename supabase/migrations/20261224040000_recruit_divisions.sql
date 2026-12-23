-- "I'm interested" on a recruiting post follows the division rule that invites and joins already
-- follow (rule 2.9): a player ranked above the team's division can't press it, unless Staff placed
-- them in that division. Posts also say which division the team plays in.

create or replace function public.recruit_interest_as(p_actor uuid, p_post_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_post public.team_recruit_posts;
  p public.profiles;
  v_team_division text;
  v_own_division text;
begin
  select * into v_post from public.team_recruit_posts where id = p_post_id;
  if v_post.id is null or not v_post.active then
    raise exception 'This team isn''t recruiting any more.' using errcode = 'P0001';
  end if;
  select * into p from public.profiles where id = p_actor;
  if p.id is null then
    raise exception 'Link your account on the site first.' using errcode = 'P0001';
  end if;
  if not p.is_player then
    raise exception 'Staff-only accounts can''t join teams.' using errcode = 'P0001';
  end if;
  if p.banned_until > now() then
    raise exception 'You are banned from league play.' using errcode = 'P0001';
  end if;
  if not public.is_profile_complete(p_actor) then
    raise exception 'Finish your profile (Activision ID, platform and rank) first.' using errcode = 'P0001';
  end if;
  if exists (
    select 1 from public.team_members tm
     where tm.user_id = p_actor and tm.season_id = v_post.season_id and tm.left_at is null and not tm.is_emergency
  ) then
    raise exception 'You''re already on a team this season.' using errcode = 'P0001';
  end if;
  if public.division_rank_problem(v_post.team_id, p_actor) is not null then
    select d.name into v_team_division
      from public.teams t join public.divisions d on d.id = t.division_id where t.id = v_post.team_id;
    select d.name into v_own_division from public.divisions d where d.id = public.player_division(p_actor);
    raise exception '%', format('This team plays in %s, and your rank (%s) is above it. %s',
      v_team_division, public.rank_label(p.cod_rank::text),
      case when v_own_division is null or v_own_division = v_team_division then 'Look for a team in a higher division.'
           else format('Look for a team in %s.', v_own_division) end) using errcode = 'P0001';
  end if;

  insert into public.team_recruit_interest (post_id, user_id) values (p_post_id, p_actor)
  on conflict do nothing;
  if not found then
    return 'already';
  end if;
  perform public.enqueue_notification('recruit_interest', jsonb_build_object('post_id', p_post_id, 'user_id', p_actor));
  return 'added';
end;
$$;

-- Adds the team's division (null with one division) and whether the caller ranks above it.
drop function public.recruit_board();
create function public.recruit_board()
returns table (
  post_id uuid,
  team_id uuid,
  team_name text,
  team_tag text,
  logo_url text,
  team_status public.team_status,
  looking_for text,
  roles text[],
  availability text,
  note text,
  updated_at timestamptz,
  open int,
  starters_open int,
  subs_open int,
  division_name text,
  above_division boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select p.id, t.id, t.name, t.tag, t.logo_url, t.status,
         p.looking_for, p.roles, p.availability, p.note, p.updated_at,
         sp.open, sp.starters_open, sp.subs_open,
         (select d.name from public.divisions d
           where d.id = t.division_id
             and (select count(*) from public.divisions o where o.season_id = t.season_id) >= 2),
         public.division_rank_problem(t.id, (select auth.uid())) is not null
    from public.team_recruit_posts p
    join public.teams t on t.id = p.team_id
    join public.seasons s on s.id = p.season_id
    cross join lateral public.team_open_spots(t.id) sp
   where p.active
     and t.status <> 'removed'
     and s.status in ('signups', 'regular', 'playoffs')
     and (s.roster_lock_at is null or now() < s.roster_lock_at)
   order by p.updated_at desc;
$$;
revoke execute on function public.recruit_board() from public;
grant execute on function public.recruit_board() to anon, authenticated;

-- Interested players a team can't invite (they pressed the button before this rule, or their rank or
-- the team's division changed since). For the team's captains and Staff.
create function public.recruit_above_division(p_post_id uuid)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select i.user_id
    from public.team_recruit_posts p
    join public.team_recruit_interest i on i.post_id = p.id
   where p.id = p_post_id
     and (public.is_captain_of(p.team_id) or public.is_admin())
     and public.division_rank_problem(p.team_id, i.user_id) is not null;
$$;
revoke execute on function public.recruit_above_division(uuid) from public, anon;
grant execute on function public.recruit_above_division(uuid) to authenticated;

-- Redraw the posts that are up, so they show their division.
select public.enqueue_notification('recruit_changed', jsonb_build_object('post_id', p.id))
  from public.team_recruit_posts p
 where p.active and p.discord_message_id is not null;
