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

- **Season awards** (once deployed): enter the missing caster stats first, then Control center → Season awards → "Draw up the
  nominees", check them, "Open voting" (5 days, can't be restarted). Break any tie there afterward; the bot posts the
  winners once no tie is left. Winners' calling cards are given by hand.

- **New bot commands** (`/team`, `/next`, `/bracket`, `/compare`): after the functions are deployed, run
  `pnpm commands:register` (they don't show in Discord until then), then Control center → Discord → "Post channel guides".

## 2. Playoffs and champions per division (plan step 6): BUILT Dec 20, 2026
- The database part is live (migration `division_playoffs`); Season 1 behaves as before. See CLAUDE.md, "Playoffs per
  division". One bracket per division on the same night; a division of 4 to 7 teams gets byes.
- Publish the new rule 5.8 with the Season 2 rulebook. If a division could start its playoffs with fewer than 8 teams,
  add a line about byes to it.

## 3. Discord division roles (plan step 7): BUILT Dec 19, 2026
- Only left to do: check the roles on the first few approved Season 2 teams.
- What was asked for:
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
- **Team applications** (Dec 20, 2026): make a private **#team-applications** channel only HSL Admin, HSL Staff and the bot can
  see, and paste its id on Control center → Discord → Channels. Without it they post in #admin-only. They're on for new
  seasons (Season settings → Team applications). Fill one out with a test team before opening signups.
- Open signups, and post the announcement.

## 5. Rulebook (plan step 8): PUBLISHED Dec 22, 2026
- Copy `docs/season2-rulebook-draft.md` into `rules/rulebook.md` (header, 2.8–2.10, the team-creation rule, 5.1, 5.2,
  5.4, 5.8, and the team application and manager lines in 3.5 and 3.14) with dated Recent changes entries, and update the #rules summary in `docs/discord-server-text.md`.
- Don't publish the new 5.8 before step 2 above is live. The rulebook goes live with the next Netlify deploy.

## 6. Season 1 leftovers: BUILT Dec 20, 2026
- Import claims move only stats once Season 1 has ended, and onboarding stops asking (migration
  `import_claims_after_season`). My Profile still offers the claim.
- The home page's between-seasons line no longer names Season 1, and the Iridescent exceptions list hides itself in
  seasons that don't need exceptions.
- Still to do by the owner: upload a winner's card for Season 2's pick'em, then name it in
  `apps/web/src/config/pickem.ts` and `PRIZE_CARDS` (`supabase/functions/_shared/pickem_messages.ts`). Without one,
  pick'em just doesn't mention a card.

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
- **Availability poll** (Dec 19, 2026): on for new seasons, shown in matchup channels and on match pages from week 1. Turn it
  off under Season settings if you don't want it.
- **Map veto** (`docs/map-veto-plan.md`): built Dec 19, 2026, on for new seasons. Before Season 2's preseason: check the map
  pool and the order on Control center → Modes & maps → Map veto, and play one through in the server.
- **Leaderboard load time:** measured Dec 20, 2026: 1.9 s on the dev server with live data, 3.0 s on the deployed site (first visit,
  before the faster first load is deployed). The 12 s seen earlier didn't come back.
