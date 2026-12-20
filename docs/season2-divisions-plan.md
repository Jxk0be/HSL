# Season 2: two divisions (plan)

Status (Dec 15, 2026): step 1 (ranks + prompt) is built and live; steps 2 (divisions as data), 3 (teams and approvals), 4 (free agents, including Staff placements, default 4) and 5 (divisions shown on the site) are built (see CLAUDE.md, Season format); step 8 is drafted in `docs/season2-rulebook-draft.md` (not published); steps 6 (playoffs per division, Dec 20) and 7 (Discord roles, Dec 19) are built. Season 1 must not change before its playoffs (Dec 19, 2026):
every step below is either invisible to Season 1 or only takes effect for the next season.

## Decisions (owner, Dec 10, 2026)

- Season 2 has two divisions. This replaces the Dec 4, 2026 "never split" decision.
  - **HSL Ascension** (upper): Crimson 2, Crimson 3, Iridescent.
  - **HSL Genesis** (lower): Gold, Platinum, Diamond, Crimson 1.
- Ranks: Gold is the minimum (Bronze and Silver can't play, as today). Top 250 can't play (as today). Iridescent can play.
- Crimson splits into Crimson 1, 2 and 3. Players whose rank is the old "Crimson" are asked to choose their tier
  ("Choose your Crimson tier" prompt). The choice is **required only for next-season actions** (create a team, join one,
  post as a free agent once Season 2 signups open), never for anything in Season 1.
- Captains pick a division when they create a team. The approval queue shows the requested division, the division
  suggested from the roster, and a warning such as "This team should be in Ascension: X is Crimson 3".
  The system allows anything; the reviewer decides and can move the team.
- Admin **and Staff** approve, deny and place teams (no change to who approves).
- Free agent posts show a division tag (site board and the Discord post).
- Player Integrity is on for Season 2 (`seasons.integrity_enabled`, already a per-season switch).

## Defaults for the open questions (change any of these before building)

1. A team's division is fixed once the season starts. Staff can move it before then. No automatic promotion or relegation.
2. A Genesis team can't invite or add a player above the division's top rank. Staff/Admin adds (Content → Teams → Roster)
   can override, and that writes an audit row.
3. Separate brackets, one per division, on the same playoff night by default (start times set per division).
4. Staff can place a free agent in a division by hand (reuses the idea of Integrity's `placed_division_id`), which wins over
   the rank tag.
5. Iridescent no longer needs a rank exception from Season 2 on (Ascension is their division). The exception flow stays for
   Season 1 until it ends. **Confirmed by the owner Dec 15, 2026; built the same day** (`seasons.iridescent_exception_required`,
   true for Season 1, false for new seasons).

## Building blocks

### 1. Ranks (safe to ship before Dec 19): DONE Dec 10, 2026
Built as below, except the gate: instead of checking for a season in `signups`, a new `seasons.crimson_tiers_required`
flag (true for new seasons, false for Season 1) decides when the old Crimson stops counting. See CLAUDE.md "Skill bracket".

- Add `crimson_1`, `crimson_2`, `crimson_3` to the `cod_rank` enum (own migration file; enum values can't be used in the
  same transaction they're added in). Keep `crimson` as a legacy value.
- `is_profile_complete()` keeps accepting legacy `crimson` (Season 1 untouched). A new `rank_needs_tier(user)` drives the
  prompt; next-season gates (team create/join, free agent post) refuse legacy `crimson` once a season in `signups` exists
  and the player isn't on a running-season team.
- Profile dropdown: Gold, Platinum, Diamond, Crimson 1, Crimson 2, Crimson 3, Iridescent (Bronze, Silver and Top 250 stay
  in the enum and are shown as "can't play", as today). Mirror in `lib/validation/profile.ts`, `RankBadge`, integrity
  labels, the bot's rank text.
- Prompt: a dismissible bar plus a small modal for legacy Crimson players; required only on the next-season actions above.

### 2. Divisions as data: DONE Dec 15, 2026
Built as below. Snapshots are refreshed on each join/post while the season is draft/signups and frozen once it plays; the old
Crimson can't be a range bound and only fits a division with no range. Admins set ranges on Control center → Season → Divisions.

- `divisions.min_rank` / `max_rank` (nullable cod_rank). Every tag, warning and check reads these: nothing hard-codes
  "Crimson 2".
- `division_for_rank(season, rank)` returns the division a rank belongs in.
- Per-season rank snapshot: `season_player_ranks (season, user, rank, recorded_at)` written when a player joins a team in
  that season or posts as a free agent. Tags and warnings use the snapshot, so a mid-season rank edit changes nothing;
  later edits are visible to staff.

### 3. Teams and approvals: DONE Dec 15, 2026
Built as below. A captain also can't pick a division whose top rank is below their own; the requested division is kept
on `teams.requested_division_id` (no FK) and the team starts there. Playing up (a lower rank in a higher division) is allowed.

- Team creation asks for the division (the season's divisions; required once a season has 2+).
- Approval queue (`TeamApprovalQueue`): requested division, suggested division (highest snapshot rank on the roster),
  warnings per player, a division select on approve. Already shows each player's suggested skill tier.
- Join guard (`team_members_guard` / invites): refuse a player above the team's division's `max_rank` unless a staff add.

### 4. Free agents: DONE Dec 15, 2026
Built as below (`player_division(user)`, `free_agent_board(..., p_division)`). Staff placing a free agent by hand (default 4)
is not built yet.

- `free_agent_board` returns the division tag; filter pills on the board.
- Discord free agent post: a "Division" field (`lfg_messages.ts`).

### 5. Un-hiding divisions on the site: DONE Dec 15, 2026
Site only, no migration; everything appears only once a season has 2+ divisions (`useDivisions().multi`), so Season 1
looks exactly as before. Rosters/TeamGrid: a section per division (`groupByDivision`, "Not placed yet" last); team page:
division in the hero eyebrow and its standing within the division; season hub: Overview standings with division pills
(the viewer's own first), capacity 16 × divisions; Matches: a division select; Leaderboard: division pills on Players
(ranks, podium and the maps bar within the division; a player's division is their team's) and Teams (one division's
table at a time); Scheduling desk and Standings/bracket already had it; Player Analysis copy no longer says "one division".
- Teams pills/cards, team page, season hub, Standings and bracket tabs (`UiTabs hide-single` shows them by itself),
  Matches filter, Leaderboard players filter (`season_leaderboard` by the team's division), Scheduling desk, Player Analysis,
  Hall of Champions (already per division).
- Season capacity: 16 per division (`DIVISION_CAPACITY` × divisions, already the formula).

### 6. Playoffs and champions (biggest change): BUILT Dec 20, 2026 (CLAUDE.md, "Playoffs per division")
- `playoff_brackets` is keyed by season today: change the key to (season, division). Auto-build per division
  (`playoff_auto_generate`), `bracket_slot` unique per season **and division**, playoff night per division,
  #playoff-general per division, playoff channels named with the division.
- Champion per division: `season_division_champions` (or a column on `divisions`); `admin_end_season` needs every
  division's champion. Hall of Champions already groups by division.
- Must not change Season 1's bracket: migrate the existing row to its Premier division in the same migration.

### 7. Discord
- Optional "Ascension" / "Genesis" roles for rostered players (`FIXED_ROLE_SPECS`).
- Standings board is already per division; schedule and results posts name the division.

### 8. Rulebook: DRAFTED Dec 15, 2026 (`docs/season2-rulebook-draft.md`, not published)
- Rewrite 2.8–2.10 (rank range, divisions, Iridescent), 5.1 (two divisions of up to 16), 5.8 (playoffs per division),
  with Recent changes entries. Keep the #rules summary in `docs/discord-server-text.md` in step.

## Order
1 (ranks + prompt) can ship any time and is invisible to Season 1 except the optional prompt. 2–5 before Season 2
signups open. 6–7 before Season 2's playoffs, but after Season 1 ends is the safest time to change `playoff_brackets`.
8 when Season 2 is announced.
