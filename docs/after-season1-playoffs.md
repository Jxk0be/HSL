# To do after Season 1's playoffs (Dec 19, 2026)

Written Dec 15, 2026, once the Season 2 divisions work (plan steps 1–5, Staff placements, Iridescent without an
exception) was merged to main (PR #1). Nothing below was started on purpose: each item either changes something Season 1
still uses, or only makes sense once Season 1 is over. Full background: `docs/season2-divisions-plan.md` (the plan),
`docs/season2-rulebook-draft.md` (rule text) and `docs/map-veto-plan.md`.

## 1. Close Season 1 (site, no code)
- Once the final is settled: Control center → Season → **End season…** (needs the champion). Check the Discord cleanup
  finished on the Season page ("Run Discord cleanup again" if it stalled).
- Give the **Season 1 Oracle** calling card to the pick'em winner (Control center → Calling cards → exclusive holders),
  and replace its placeholder art if there's a real one.

## 2. Playoffs and champions per division (plan step 6, the biggest change)
- `playoff_brackets` is keyed by season: make it (season, division), moving Season 1's row to its Premier division in
  the same migration.
- Per division: the automatic bracket build (`playoff_auto_generate`, trigger `matches_playoff_auto`, `regular_matches_left`
  counted per division), `bracket_slot` unique per season **and division**, the playoff night (`admin_set_playoff_night`,
  `playoff_night`), round 1/2 scheduling limits, #playoff-general and the playoff channel names.
- A champion per division (a column on `divisions` or a `season_division_champions` table); `season_champion`,
  `admin_end_season` and the End season drawer need every division's champion. Hall of Champions already groups by division.
- Site: bracket panel and `/playoffs` per division (tabs with `hide-single`), the Playoffs header button, pick'em
  (one bracket per division: `pickem_brackets`, `pickem_bracket_open`, leaderboards).
- Owner decision still open (plan default 3): one 8-team bracket per division on the same night. Confirm before building.

## 3. Discord division roles (plan step 7)
- Rostered players get their team's division role automatically (owner, Dec 15, 2026: it must be automatic). Free agents
  don't (their #free-agents post already shows the division).
- Bot: one role per division, named from `divisions.name` (store the role id on the division), added in `desiredRoles`
  (`discord-sync/plan.ts`) next to the team role, and counted as HSL-managed so it's removed when they leave.
- Database: the teams sync trigger doesn't fire on a `division_id` change today; add it so Staff moving a team swaps
  everyone's role.
- Season cleanup (`season_cleanup.ts`) removes division roles too. Standings board is already per division; name the
  division in schedule and results posts.
- This is the code that sets every member's roles (see the Dec 8, 2026 outage in CLAUDE.md): test on a few accounts, and
  make every failed read throw rather than remove roles.

## 4. Set up Season 2 (site, no code)
- Control center → Season: create Season 2 (draft), set weeks, roster lock and playoff night. Leave Player Integrity on,
  Crimson tiers required and the Iridescent exception off (all three already default that way for new seasons).
- Divisions tab: add **HSL Ascension** (tier 1, Crimson 2 – Iridescent) and **HSL Genesis** (tier 2, Gold – Crimson 1).
- Then check the screens nobody has seen live yet, now that there are two divisions: the division picker on My Team →
  Create a team, the approval queue's advice and division select, the Divisions tab ranks and "Players placed by hand",
  division pills on /free-agents, Rosters sections, Matches and Leaderboard filters.
- Open signups, and post the announcement.

## 5. Rulebook (plan step 8)
- Copy `docs/season2-rulebook-draft.md` into `rules/rulebook.md` (header, 2.8–2.10, the team-creation rule, 5.1, 5.2,
  5.4, 5.8) with dated Recent changes entries, and update the #rules summary in `docs/discord-server-text.md`.
- Don't publish the new 5.8 before step 2 above is live. The rulebook goes live with the next Netlify deploy.

## 6. Season 1 leftovers
- **Import claims:** a Season 1 claim puts the player on their imported team when approved. Once Season 1 ends it should
  only move their stats, and onboarding should stop asking "Already on one of the official teams for Season 1?" by default.
- **Home copy:** the status line "Season 1 · Signups open soon" is hard-coded in `apps/web/src/content/home.ts`.
- **Pick'em:** name Season 2's winner card in `apps/web/src/config/pickem.ts` and `PRIZE_CARDS` in
  `supabase/functions/_shared/pickem_messages.ts`.
- **Bring your team back (optional):** teams belong to one season, so returning teams start from scratch. A button that
  copies name, tag, logo and banner from last season's team would save captains time.
- **Roster approvals:** the Iridescent exceptions list no longer matters once Season 2 is the active season; hide it
  when `iridescent_exception_required()` is false.

## 7. Team managers (owner decision, Dec 16, 2026; BUILT Dec 16, 2026, see CLAUDE.md)
Built early on the owner's call (migrations `team_manager_enum` + `team_managers`, rule 3.14). The notes below are
the design as decided; the creator-is-captain suggestion is how it works (the creator stays captain).

A team can have a **manager**: someone who runs the team but isn't a player on it. The only way a manager plays is as an
**emergency sub** (rule 4.3), approved by Staff like any other. Asked for by a Season 1 sub who wants to run their own
team for Season 2. Build for Season 2 only; nothing changes before Season 1's playoffs.

Defaults below are suggestions; confirm them before building:
- One manager per team, in a new `team_members.role` value `manager`. Doesn't count toward the 4 starters / 3 subs / 7.
- Counts as being on that team for the season: a manager can't play for, captain or manage any other team that season.
- Can do what a co-captain does (invites, roster changes, match times, check-in, reports, disputes), but is never
  picked in a check-in and never listed as a starter or sub.
- Emergency sub only for **their own team** (owner, Dec 16, 2026: never for another team), with every rule 4.3 limit: the team has
  fewer than 4 eligible players, Staff approve it, one match at a time, none after the roster lock or in the playoffs.
  Today `can_emergency_sub` refuses anyone on a team, so this is an exception for the team's own manager.
- Who gives the spot (owner, Dec 16, 2026): three ways, nothing else.
  - **The captain** invites someone as manager (a normal invite with role `manager`; the player accepts or declines,
    and the captain can remove them). Not the co-captain, like picking the co-captain.
  - **Creating a team**: Create a team gets a "Manage this team instead of playing" choice, so the creator becomes its
    manager instead of its first starter. Suggested (not confirmed): that manager is also the captain until they hand
    captaincy to a player with `transfer_captaincy`, since a team always starts with a captain.
  - **Admin and Staff** (owner, Dec 16, 2026) give or remove the manager spot on any team from Control center →
    Content → Teams → Roster (`StaffRosterModal`, `admin_add_player` with role `manager`), audited like other Staff
    roster changes; Staff are recused from teams they're on, Admins aren't.
- Roster lock (owner, Dec 16, 2026): still applies to players exactly as today. The manager spot itself can be given,
  taken or handed over after the lock, since a manager can't play after it anyway (no emergency subs once rosters
  lock), so it changes nothing about who plays.
- Their stats from an emergency sub count like any sub's (under the team they played for).
- Discord: the team role (team channels) and the Captain role, not Free Agent.
- Touches: `team_members` role check and `team_members_guard`, invites (invite someone as manager), `is_captain_of`,
  `eligible_checkin_players`, `roster_requests_guard` / `can_emergency_sub`, `team_open_spots`, `desiredRoles`, the roster
  UI (My Team, team page, `StaffRosterModal`), and a rulebook entry in sections 3 and 4.

## 8. Later
- **Map veto** (`docs/map-veto-plan.md`, nothing built): turn-based ban/pick/side veto before matches. Big on its own;
  doesn't block signups.
- **Leaderboard load time:** `/leaderboard` takes about 12 seconds to show on the dev server (it did before the Season 2
  changes too) although each query answers in under 0.2s. Worth profiling.
