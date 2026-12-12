-- Unlock messages (docs/achievements-levels-plan.md, step 7): a toast on the site and a post in Discord.
-- Still no triggers on results: the hsl-progress job finds what's new and queues it.

---------------------------------------------------------------- What was already announced
-- Each unlock is announced at most once, even if it's lost and earned again. No read grant: not public.
alter table public.player_achievements add column announced_at timestamptz;
update public.player_achievements set announced_at = now() where unlocked_at is not null;

-- The highest level the player has been told about, and the highest one Discord has been told about.
alter table public.player_progress
  add column seen_level smallint not null default 1,
  add column announced_level smallint not null default 1;
update public.player_progress set seen_level = level, announced_level = level;

---------------------------------------------------------------- Bulk changes are not news
-- As before, plus: a new rarity (it pays different XP) or coming back from retirement also waits for a full
-- pass, so nobody gets a message for it. By-hand ones have no history to catch up on.
create or replace function public.achievements_guard()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'DELETE' then
    if exists (select 1 from public.player_achievements pa where pa.achievement_id = old.id and pa.unlocked_at is not null) then
      raise exception 'Players already have "%", so it can''t be deleted. Retire it instead: they keep it and nobody new can unlock it.', old.name
        using errcode = 'P0001';
    end if;
    return old;
  end if;
  new.name := btrim(new.name);
  new.description := btrim(new.description);
  new.updated_at := now();
  if tg_op = 'INSERT' then
    new.created_by := (select auth.uid());
    new.created_at := now();
    new.backfilled_at := case when new.metric = 'manual' then now() end;
    return new;
  end if;
  -- Only removing the creator's account may change created_by (to null).
  new.created_by := case when new.created_by is null then null else old.created_by end;
  new.created_at := old.created_at;
  if not public.is_internal() then
    new.backfilled_at := old.backfilled_at;
  end if;
  if (new.metric, new.target, new.mode_id, new.season_id) is distinct from (old.metric, old.target, old.mode_id, old.season_id) then
    if exists (select 1 from public.player_achievements pa where pa.achievement_id = old.id and pa.unlocked_at is not null) then
      raise exception 'Players already have "%", so its goal can''t change. Retire it and make a new one instead.', old.name
        using errcode = 'P0001';
    end if;
    new.backfilled_at := case when new.metric = 'manual' then now() end;
  elsif new.rarity <> old.rarity or (new.metric <> 'manual' and new.active and not old.active) then
    new.backfilled_at := null;
  end if;
  return new;
end;
$$;

do $$
begin
  perform set_config('hal.no_audit', 'on', true), set_config('hal.internal', 'on', true);
  update public.achievements set backfilled_at = now() where backfilled_at is null and metric = 'manual';
  perform set_config('hal.no_audit', '', true), set_config('hal.internal', '', true);
end;
$$;

-- As before; a full pass now settles every waiting achievement, retired and by-hand ones too.
create or replace function public.achievements_refresh(p_user_ids uuid[] default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_prev text := coalesce(current_setting('hal.no_audit', true), '');
  v_internal text := coalesce(current_setting('hal.internal', true), '');
begin
  with vals as materialized (select * from public.achievement_values(p_user_ids)),
  fresh as (
    select v.user_id, v.achievement_id, v.value from vals v
    union all
    -- Had something before, has nothing now.
    select pa.user_id, pa.achievement_id, 0
      from public.player_achievements pa
      join public.achievements a on a.id = pa.achievement_id and a.active and a.metric <> 'manual'
     where (p_user_ids is null or pa.user_id = any (p_user_ids))
       and not exists (select 1 from vals v where v.user_id = pa.user_id and v.achievement_id = pa.achievement_id)
  )
  insert into public.player_achievements as pa (user_id, achievement_id, progress, unlocked_at, seen_at)
  select f.user_id, f.achievement_id, f.value,
         case when f.value >= a.target then now() end,
         case when f.value >= a.target and a.backfilled_at is null then now() end
    from fresh f join public.achievements a on a.id = f.achievement_id
  on conflict (user_id, achievement_id) do update
     set progress = excluded.progress,
         unlocked_at = case when excluded.unlocked_at is not null then coalesce(pa.unlocked_at, excluded.unlocked_at) end,
         -- Kept when it locks again, so earning it back isn't news. An unlock already waiting stays news.
         seen_at = case when pa.unlocked_at is null then coalesce(pa.seen_at, excluded.seen_at) else pa.seen_at end,
         pinned_position = case when excluded.unlocked_at is not null then pa.pinned_position end
   where pa.progress is distinct from excluded.progress
      or (pa.unlocked_at is null) <> (excluded.unlocked_at is null);

  if p_user_ids is null and exists (select 1 from public.achievements where backfilled_at is null) then
    perform set_config('hal.no_audit', 'on', true), set_config('hal.internal', 'on', true);
    update public.achievements set backfilled_at = now() where backfilled_at is null;
    perform set_config('hal.no_audit', v_prev, true), set_config('hal.internal', v_internal, true);
  end if;
end;
$$;

-- As before, plus the news. A pass that follows a bulk change (a new or changed achievement, a new XP
-- value) moves the levels quietly; a level the player hadn't seen yet stays news.
create or replace function public.progress_refresh(p_user_ids uuid[] default null)
returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_changed integer;
  v_quiet boolean;
  n record;
begin
  perform pg_advisory_xact_lock(hashtext('hsl_progress'));
  v_quiet := coalesce(current_setting('hal.progress_quiet', true), '') = 'on'
    or exists (select 1 from public.achievements where backfilled_at is null);
  perform public.achievements_refresh(p_user_ids);  -- first: unlocks give XP
  with fresh as (
    select p.id as user_id, coalesce(sum(x.points), 0)::integer as xp,
           coalesce(jsonb_object_agg(x.key, jsonb_build_object('count', x.count, 'points', x.points))
                    filter (where x.key is not null), '{}'::jsonb) as sources
      from public.profiles p
      left join public.player_xp_lines(p_user_ids) x on x.user_id = p.id
     where p_user_ids is null or p.id = any (p_user_ids)
     group by p.id
  )
  insert into public.player_progress as pp (user_id, xp, level, sources, seen_level)
  select f.user_id, f.xp, l.level, f.sources, case when v_quiet then l.level else 1 end
    from fresh f cross join lateral (select public.level_for_xp(f.xp) as level) l
  on conflict (user_id) do update
     set xp = excluded.xp, level = excluded.level, sources = excluded.sources, updated_at = now(),
         seen_level = case when v_quiet and pp.level <= pp.seen_level then greatest(pp.seen_level, excluded.level) else pp.seen_level end
   where (pp.xp, pp.level, pp.sources) is distinct from (excluded.xp, excluded.level, excluded.sources);
  get diagnostics v_changed = row_count;

  -- Discord: Epic and Legendary unlocks, and every 10th level. The scheduler makes one post per player.
  for n in with new_unlocks as (
    update public.player_achievements pa set announced_at = now()
      from public.achievements a
     where a.id = pa.achievement_id and pa.unlocked_at is not null and pa.announced_at is null
       and (p_user_ids is null or pa.user_id = any (p_user_ids))
    returning pa.user_id, pa.achievement_id, a.rarity in ('epic', 'legendary') and pa.seen_at is null as post
  ),
  risen as (
    select pp.user_id, pp.level, pp.announced_level from public.player_progress pp
     where pp.level > pp.announced_level and (p_user_ids is null or pp.user_id = any (p_user_ids))
  ),
  told as (
    update public.player_progress pp set announced_level = r.level from risen r where pp.user_id = r.user_id
  ),
  news as (
    select u.user_id, u.achievement_id, null::integer as level from new_unlocks u where u.post
    union all
    select r.user_id, null, r.level / 10 * 10 from risen r where not v_quiet and r.level / 10 * 10 > r.announced_level
  )
  select w.user_id, max(w.level) as level,
         coalesce(jsonb_agg(w.achievement_id) filter (where w.achievement_id is not null), '[]'::jsonb) as ids
    from news w group by w.user_id
  loop
    perform public.enqueue_notification('player_unlocks',
      jsonb_build_object('user_id', n.user_id, 'level', n.level, 'achievement_ids', n.ids));
  end loop;
  return v_changed;
end;
$$;

-- One value changes everyone's level at once, so that pass is quiet. What players earned before it is
-- settled first, so it still counts as news.
create or replace function public.admin_set_xp_rule(p_key text, p_points integer)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_owner() then
    raise exception 'Only Admins can change XP values' using errcode = '42501';
  end if;
  if p_points is null or p_points < 0 or p_points > 10000 then
    raise exception 'XP has to be a whole number from 0 to 10,000' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.xp_rules where key = p_key) then
    raise exception 'XP value not found' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.xp_rules where key = p_key and points = p_points) then
    return;
  end if;
  perform public.progress_refresh();
  update public.xp_rules set points = p_points where key = p_key;
  perform set_config('hal.progress_quiet', 'on', true);
  perform public.progress_refresh();
  perform set_config('hal.progress_quiet', '', true);
end;
$$;

---------------------------------------------------------------- The site
-- What the signed-in player hasn't been told yet, marked as seen in the same step, so two open tabs never
-- show it twice. level is null when they haven't gone up; from_level is the last one they were told about.
create function public.take_unlock_news()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  v_list jsonb;
  v_from integer;
  v_level integer;
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  perform 1 from public.player_achievements pa
    where pa.user_id = v_uid and pa.unlocked_at is not null and pa.seen_at is null order by pa.achievement_id for update;
  with taken as (
    update public.player_achievements pa set seen_at = now()
     where pa.user_id = v_uid and pa.unlocked_at is not null and pa.seen_at is null
    returning pa.achievement_id
  )
  select coalesce(jsonb_agg(jsonb_build_object('name', a.name, 'rarity', a.rarity, 'icon', a.icon, 'image_url', a.image_url, 'xp', r.points)
                            order by a.sort_order, a.name), '[]'::jsonb)
    into v_list
    from taken t
    join public.achievements a on a.id = t.achievement_id
    join public.xp_rules r on r.key = 'achievement_' || a.rarity;
  select pp.seen_level, pp.level into v_from, v_level
    from public.player_progress pp where pp.user_id = v_uid and pp.level > pp.seen_level for update;
  if found then
    update public.player_progress set seen_level = v_level where user_id = v_uid;
  end if;
  return jsonb_build_object('achievements', v_list, 'level', v_level, 'from_level', v_from);
end;
$$;
revoke execute on function public.take_unlock_news() from public, anon, authenticated;
grant execute on function public.take_unlock_news() to authenticated, service_role;

-- Replaced by take_unlock_news(); nothing ever called it.
drop function public.mark_achievements_seen();
