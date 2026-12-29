# Staff permission audit (build step 4, Dec 3, 2026)

Labels: stored `owner` = **Admin**, stored `admin` = **Staff**, `caster` = **Caster**.
`is_owner()` = Admin only. `is_admin()` = Admin or Staff. `can_staff_match` / `can_staff_team` = `is_admin()` plus recusal; Admins (owner) are exempt from recusal since Dec 5, 2026 (migration `admins_not_recused`).
Audited on the live HSL database (`scyhqkkyuvtdojxyffzj`): every function body and RLS policy that calls
`is_owner`, `is_admin`, `is_staff`, `has_role` or `can_staff_*`, plus the Edge Function gates.

"Today" = before migration `20261203230000_hsl_roles`. Only one row changed.

## Admin only (`is_owner`)

| What | Gate | Today | Should | Change |
| --- | --- | --- | --- | --- |
| `seasons` insert/update/delete (incl. every season setting) | RLS `owner manages seasons` | Admin | Admin | — |
| End a season: `admin_end_season`, `season_end_preview`, Discord cleanup rerun (discord-sync `season_cleanup`) | `is_owner()` / owner JWT | Admin | Admin | — |
| `divisions` insert/update/delete | RLS `owner manages divisions` | Admin | Admin | — |
| `staff_roles` insert/delete (user roles) | RLS `owner grants/revokes roles` (no update policy) | Admin | Admin | — |
| `profiles.is_player` (non-playing accounts) | `profiles_guard` | Admin | Admin | — |
| `app_settings` insert/update/delete (Discord channels, guides) | RLS `owner manages settings` | Admin | Admin | — |
| `announcement_settings` update (automatic posts toggle) | RLS | **Admin + Staff** | Admin | **Fixed**: policy now `is_owner()` |
| XP values: `admin_set_xp_rule` (recalculates everyone; `xp_rules` has no direct writes) | `is_owner()` | Admin | Admin | — |
| `season-media` bucket (season banners) | storage RLS | Admin | Admin | — |
| `discord_sync_errors` read | RLS | Admin | Admin | — |
| discord-sync `full_resync`, `post_guides` | Edge Function `has_role_for(owner)` | Admin | Admin | — |
| Last Admin can't be removed | `staff_roles_guard` | — | — | message now says "at least one Admin" |

## Admin and Staff (`is_admin` / `can_staff_*`)

| What | Gate | Today | Should |
| --- | --- | --- | --- |
| Disputes: resolve/delete, evidence, comments | `can_staff_match` RLS, `add_dispute_comment` | Admin + Staff | Admin + Staff |
| Mismatches: queue, resolve | `admin_mismatch_queue`, `resolve_mismatch`, `stat_mismatches` RLS | Admin + Staff | Admin + Staff |
| Roster approvals: teams (approve/deny), team_members, roster_requests, emergency subs | `can_staff_team` / `can_staff_match` RLS, `teams_guard` | Admin + Staff | Admin + Staff |
| Team applications (Dec 20, 2026): `admin_team_applications` (read, recused teams flagged without answers), `admin_approved_application` (read one approved team's, refused when recused), `admin_return_application`; private tables with no grants. `admin_approve_without_application` is Admins only, with a public reason | `is_admin` + `can_staff_team`; `is_owner` to approve without one | Admin + Staff; Admin | Admin + Staff; Admin |
| Rank exceptions | `set_rank_exception` | Admin + Staff | Admin + Staff |
| Hide players from the leaderboards | `admin_hide_from_leaderboard`, `admin_unhide_from_leaderboard`, `leaderboard_hidden_list` (recusal: `can_staff_team`) | Admin + Staff | Admin + Staff |
| Content: matches (insert/update/delete), match_maps, player_map_stats, report_submissions, checkins, penalties, free agent posts, recruit posts (`recruit_remove`), team logos | RLS + functions | Admin + Staff | Admin + Staff |
| Results and forfeits: `admin_set_result` (reason required, also on the match page), `admin_clear_result`, `admin_forfeit` | `can_staff_match` | Admin + Staff | Admin + Staff |
| Scheduling desk: `scheduling_desk`, `match_time_history` (read); `admin_set_match_time`, `admin_extend_deadline`, `admin_forfeit_match` (write, reason required, audited) | `is_admin` (reads, with a `recused` flag); `desk_match_for_update` = `is_admin` + `can_staff_match` (writes) | Admin + Staff | Admin + Staff |
| Staff roster control: `admin_add_player` (add with no invite), `remove_player` on any player incl. the captain, `admin_set_team_captain`, co-captain and starter/sub updates | `is_admin` + `can_staff_team` | Admin + Staff | Admin + Staff |
| Imported players (step 11): `admin_imported_players` (read, with a `recused` flag), `imported_players` / `imported_map_stats` (RLS read); `admin_link_imported_player`, `admin_merge_imported_players`, `admin_remove_imported_player`, `admin_set_team_captain` (write, audited) (rows with `source = 'sheet'` are added by name through `caster_save_stats`, by whoever may enter that match's stats) | `is_admin` + `can_staff_team` for the player's team (and, when linking, the account's team) | Admin + Staff | Admin + Staff |
| Season 1 claims (Dec 6, 2026): `admin_imported_claims` (read, with a `recused` flag), `admin_review_imported_claim` (approve = the link path + deny other pending claims on the row; deny needs a reason; audited); `imported_player_claims` (RLS read: own rows or `is_admin`, no direct writes); players call `claimable_imported_players`, `claim_imported_player`, `cancel_imported_claim`, `my_imported_claims` (signed in, own data only, never Discord ids) | `is_admin` + `can_staff_team` for the player's team and the account's team | Admin + Staff | Admin + Staff |
| Players and bans: `ban_player`, `admin_remove_account`, `admin_kick_from_discord`, stat flags | `is_admin` + `account_action_block` | Admin + Staff | Admin + Staff |
| Team delete | `admin_delete_team` | Admin + Staff | Admin + Staff |
| Schedule generation | `create_matches` | Admin + Staff | Admin (Dec 8, 2026) |
| Playoff bracket setup (one per division) | `playoff_generate` (`playoff_advance`, `playoff_advance_bracket`, `playoff_groups` and `playoff_bracket_id` are internal) | Admin + Staff | Admin (Dec 8, 2026) |
| Preseason: invites, cancel pairing | `preseason_send_invites`, `preseason_cancel_pairing` | Admin + Staff | Admin + Staff |
| Preseason pairings | `preseason_generate` (stamps `seasons.preseason_generated_at` as SECURITY DEFINER) | Admin + Staff | Admin (Dec 8, 2026) |
| Map pool: game_modes, maps, map_modes, GAs, `map-media` bucket | RLS `is_admin` | Admin + Staff | Admin + Staff (league content, not a season setting) |
| Achievements (Dec 12, 2026): add, edit, retire, delete (`achievements`; the goal is locked and deleting refused once a player has it), pictures (`achievements` bucket, incl. read so old files can be deleted), `admin_preview_achievement` (counts who meets a goal, saves nothing) | RLS / storage RLS / function `is_admin`, `achievements_guard` | Admin + Staff | Admin + Staff |
| Achievements given by hand: `admin_grant_achievement`, `admin_revoke_achievement` (reason required, audited without the reason) | `is_admin`; Staff can't change their own, Admins can | Admin + Staff | Admin + Staff |
| Calling card levels (Dec 12, 2026): `calling_cards.min_level`, and `builtin_calling_cards` name, rarity, description and level (update only; rows come from migrations) | RLS `is_admin` | n/a | Admin + Staff |
| Announcements: preview / post now / custom | discord-sync `is_admin_for` | Admin + Staff | Admin + Staff |
| 8s: see, remove from and clear the queue | `admin_eights_queue`, `admin_eights_remove_from_queue`, `admin_eights_clear_queue` (`is_admin`) | Admin + Staff | Admin + Staff |
| 8s: settle disputed match | `eights_resolve` (`is_admin_for`) | Admin + Staff | Admin + Staff |
| Overview | `admin_overview` | Admin + Staff | Admin + Staff |
| Health | `admin_health`, `client_errors` read (migration `client_errors_admin_only`) | Admin + Staff | Admin (Dec 8, 2026) |
| Read: app_settings, draft seasons, check-ins, invites, report drafts, screenshots | RLS | Admin + Staff | Admin + Staff |
| Casting desk: claim / go live / VOD for any match, take over another caster | `claim_broadcast`, `set_broadcast`, `set_vod` | Admin + Staff (+ own matches for Casters) | same |
| Match comments: remove an abusive comment / restore it (Dec 16, 2026) | `admin_remove_match_comment`, `admin_restore_match_comment` | Admin + Staff (`is_admin()`, recusal via `can_staff_match`, Admins exempt) | same |
| Caster stats: enter / replace a match's stat sheet, screenshots in `screenshots/casters/` | `caster_save_stats`, `can_enter_stats[_for]`, storage policies | Admin + Staff, Casters on unclaimed or own claimed matches; never a party (recusal) | same |
| Caster section reads: player picker, sheet, stats queue, sheet screenshots | `stat_player_options`, `caster_sheet`, `caster_stats_queue`, `is_stats_staff` | Admin + Staff + Caster | same |
| Refresh the server member list | discord-sync `refresh_members` (admin or caster JWT) | Admin + Staff + Caster | same |

## Integrity Director and Admin (`is_integrity`, Dec 8, 2026)

The Integrity Director (`staff_roles` value `integrity`) gets only this; give the person Staff too for the rest of the Control center. Staff alone can't open it.

| What | Gate | Today | Should |
| --- | --- | --- | --- |
| Player Integrity tab: `integrity_queue` (flags with contact details incl. Discord id, restrictions, recent reviews), `integrity_check_now` | `is_integrity()` | Admin + Integrity Director | same |
| `integrity_mark_valid`, `integrity_restrict` (reason required, audited) | `integrity_review_for_update` = `is_integrity()` + `integrity_recused` (yourself or a teammate this season; Admins exempt) | Admin + Integrity Director | same |
| `admin_lift_integrity_restriction` (optional division placement, audited) | `is_owner()` | Admin | Admin |
| Bot: `integrity_refresh`, `integrity_feed_claim`, `integrity_feed_outcomes` | service role only | bot | bot |

## Any staff role (`is_staff`)

| What | Today | Should |
| --- | --- | --- |
| Raw `audit_log` read | Admin + Staff + Caster | same (private keys are stripped anyway) |

## Not built yet (nothing blocks them)

- Season 2 divisions (Dec 15, 2026): division rank ranges are Admin-only (the existing "owner manages divisions" policy). Moving a team's division, its requested division, and adding a player above a division's top rank go through `can_staff_team` (Admin + Staff, recusal); captains and players are refused (`teams_placement`, `team_members_division_rank`, `team_invites_division_rank`; tested in `team_divisions_test.sql`). Placing a player in a division by hand (`admin_place_player`) is Admin + Staff (`is_admin()`), recused from yourself and teammates (Admins exempt), with a public reason.
- Scheduling desk (step 10): done; writes use `can_staff_match` like the other match functions (tested in `scheduling_desk_test.sql`).

## Season awards (Dec 19, 2026)

- Drawing up nominees, opening voting and breaking ties (`admin_awards_prepare`, `admin_awards_open`, `admin_award_break_tie`): Admin only.
- Adding and removing a nominee (`admin_award_add`, `admin_award_remove`): Admin + Staff, recused from themselves and teammates (Admins exempt), with a public reason. Nobody, Admins included, can read a ballot or a count before voting closes (tested in `season_awards_test.sql`).

## Availability poll (Dec 19, 2026)

- The two teams' players (not managers, emergency subs or banned players) answer for themselves: `save_availability(match, slots)`.
- The two teams (managers included), Staff and Admins can see who picked what: `match_availability_poll(match)` and `match_availability`.
  Nobody else can.
- Only a captain, co-captain or manager can propose a suggested time (`match_propose_time`, unchanged).
- Admins turn it on or off per season (`seasons.availability_poll_enabled`).

## Map veto (Dec 19, 2026)

- Taking a turn (`veto_act` on the site, `veto_act_as` for the bot, service role only): the captain, co-captain or manager of the team whose turn it is.
- Start, pause, resume, start over, change a map or side, finish (`admin_veto`): Admin + Staff, recused from their own team's matches (Admins exempt), with a public reason; one audit row each.
- Order and timer (`admin_save_veto_template`) and the maps in the veto pool (`map_modes`): Admin + Staff, like the map pool. Turning it on or off for a season: Admin.
- Anyone can read a veto (`map_vetoes`, `map_veto_steps`), except who pressed the button (`acted_by`).

## Tournaments (Dec 23, 2026)

- Create, edit, open, cancel, remove a team, make the bracket and set, forfeit or clear a score (`admin_tournament_*`): Admin + Staff, recused from a tournament they play in (Admins exempt).
- Enter a team, invite, take players off, withdraw and report a score: that team's captain. Accepting an invite or leaving: the player.
- Anyone can read a tournament once registration opens; drafts are for Admin and Staff.

## Entry fee (Dec 23, 2026)

- Taking a scrim down (`admin_remove_scrim`, with a public reason): Admin + Staff, recused from scrims their own team is in (Admins exempt).
- Marking a team as paid, changing its comment and taking the mark back (`admin_set_team_paid`), and the list (`admin_team_payments`): Admin + Staff, recused from their own team (Admins exempt; recused Staff see that it's paid, not the comment). Nobody can approve an unpaid team, Admins included (`teams_approval_guard`; tested in `team_payments_test.sql`).
- Seeing whether their own team is marked as paid (`my_team_payment`, the date only): that team's captain, co-captain and manager.

## Audit log labels

`actor_role` values stay `owner` / `admin` / `caster` / `system`, plus `integrity` on Player Integrity rows ("Integrity Director jake …"). `audit_summary` and `audit_row_label` now use
`public.role_label()`: "Admin jake …", "Staff jake …", "HSL bot …", "Staff role for jake".
