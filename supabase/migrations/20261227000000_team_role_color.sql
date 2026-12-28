-- Teams choose the color of their Discord role (owner, Dec 27, 2026).
-- teams.role_color: '#rrggbb' in lower case, or null when the team never picked one (the bot then leaves the
-- role as it is). Set by the team's captains or Staff through the existing teams policies; discord-sync applies it.

-- Readable on Discord's dark background, and not close to the HSL Admin / HSL Staff role colors, so a team
-- can't look like staff. Mirrored by roleColorProblem() in apps/web/src/lib/teamColors.ts.
create function public.team_role_color_ok(p_color text)
returns boolean
language plpgsql
immutable
set search_path = ''
as $$
declare
  r int; g int; b int;
begin
  if p_color is null then
    return true;
  end if;
  if p_color !~ '^#[0-9a-f]{6}$' then
    return false;
  end if;
  r := get_byte(decode(substr(p_color, 2), 'hex'), 0);
  g := get_byte(decode(substr(p_color, 2), 'hex'), 1);
  b := get_byte(decode(substr(p_color, 2), 'hex'), 2);
  return 299 * r + 587 * g + 114 * b >= 100000
     -- HSL Admin #d5a945 and HSL Staff #d91f2b: at least 45 apart.
     and (r - 213) * (r - 213) + (g - 169) * (g - 169) + (b - 69) * (b - 69) >= 2025
     and (r - 217) * (r - 217) + (g - 31) * (g - 31) + (b - 43) * (b - 43) >= 2025;
end;
$$;
revoke all on function public.team_role_color_ok(text) from public;
-- The check constraint runs as whoever saves the team.
grant execute on function public.team_role_color_ok(text) to anon, authenticated, service_role;

alter table public.teams
  add column role_color text
  constraint teams_role_color_ok check (public.team_role_color_ok(role_color));

-- An approved team's new color is synced to Discord, and a team that comes back keeps its color.
do $patch$
declare
  r record;
  v text;
  v_new text;
begin
  for r in
    select * from (values
      ('discord_sync_teams_trigger', 'and (new.division_id is not distinct from old.division_id or new.status <> ''approved'')',
        'and ((new.division_id, new.role_color) is not distinct from (old.division_id, old.role_color) or new.status <> ''approved'')'),
      ('bring_back_team', 'insert into public.teams (season_id, name, tag, description, captain_id,',
        'insert into public.teams (season_id, name, tag, description, role_color, captain_id,'),
      ('bring_back_team', 't.description, v_uid, p_division_id,', 't.description, t.role_color, v_uid, p_division_id,')
    ) as x(fn, old_text, new_text)
  loop
    select replace(pg_get_functiondef(p.oid), E'\r\n', E'\n') into strict v
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname = r.fn;
    v_new := replace(v, r.old_text, r.new_text);
    if v_new = v then
      raise exception 'team_role_color: nothing to replace in % (%)', r.fn, r.old_text;
    end if;
    execute v_new;
  end loop;
end
$patch$;
