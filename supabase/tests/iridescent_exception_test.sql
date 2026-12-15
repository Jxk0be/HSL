-- Iridescent exception per season (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  u uuid := gen_random_uuid();
  v_season uuid;
  v_checks int := 0;
  v_alerts int;
begin
  -- Season 1 and every season that existed before keep the exception.
  if exists (select 1 from public.seasons where name = 'Season 1' and not iridescent_exception_required) then
    raise exception 'FAIL: Season 1 must keep the Iridescent exception';
  end if;
  v_checks := v_checks + 1;

  insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
  values (u, 'authenticated', 'authenticated', u || '@test.hal', jsonb_build_object('provider_id', 'd-' || u, 'full_name', 'ir' || left(u::text, 6)), now(), now());
  update public.profiles set activision_id = 'ir' || left(u::text, 8) || '#1234567', platform = 'xbox', cod_rank = 'gold' where id = u;

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status, iridescent_exception_required)
    values ('IR Test ' || gen_random_uuid(), 'signups', true) returning id into v_season;
  end if;

  -- While the active season requires it: Iridescent without an exception can't play, and Staff are alerted.
  update public.seasons set iridescent_exception_required = true where id = v_season;
  select count(*) into v_alerts from public.notifications_outbox where type = 'rank_exception_needed' and payload ->> 'user_id' = u::text;
  update public.profiles set cod_rank = 'iridescent' where id = u;
  if public.is_profile_complete(u) or public.rank_block_reason(u) not like 'Iridescent players need an exception%' then
    raise exception 'FAIL: Iridescent needs an exception while the season requires one';
  end if;
  if (select count(*) from public.notifications_outbox where type = 'rank_exception_needed' and payload ->> 'user_id' = u::text) <> v_alerts + 1 then
    raise exception 'FAIL: picking Iridescent should alert Staff while an exception is required';
  end if;
  v_checks := v_checks + 1;

  -- New seasons don't require it: Iridescent plays, nobody is alerted.
  update public.profiles set cod_rank = 'gold' where id = u;
  update public.seasons set iridescent_exception_required = false where id = v_season;
  if public.iridescent_exception_required() then raise exception 'FAIL: the switch should be off'; end if;
  select count(*) into v_alerts from public.notifications_outbox where type = 'rank_exception_needed' and payload ->> 'user_id' = u::text;
  update public.profiles set cod_rank = 'iridescent' where id = u;
  if not public.is_profile_complete(u) or public.rank_block_reason(u) is not null then
    raise exception 'FAIL: Iridescent should play without an exception';
  end if;
  if (select count(*) from public.notifications_outbox where type = 'rank_exception_needed' and payload ->> 'user_id' = u::text) <> v_alerts then
    raise exception 'FAIL: no Staff alert when no exception is needed';
  end if;
  v_checks := v_checks + 1;

  -- A new season starts without it.
  if (select column_default from information_schema.columns
       where table_schema = 'public' and table_name = 'seasons' and column_name = 'iridescent_exception_required') <> 'false' then
    raise exception 'FAIL: new seasons should not require the exception';
  end if;
  v_checks := v_checks + 1;

  -- Bronze, Silver and Top 250 still can't play.
  update public.profiles set cod_rank = 'top250' where id = u;
  if public.is_profile_complete(u) then raise exception 'FAIL: Top 250 still can''t play'; end if;
  update public.profiles set cod_rank = 'silver' where id = u;
  if public.is_profile_complete(u) or public.rank_block_reason(u) not like '%Gold to Iridescent%' then
    raise exception 'FAIL: Silver still can''t play (got %)', public.rank_block_reason(u);
  end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end
$test$;
