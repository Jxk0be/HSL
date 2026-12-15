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

## 7. Later
- **Map veto** (`docs/map-veto-plan.md`, nothing built): turn-based ban/pick/side veto before matches. Big on its own;
  doesn't block signups.
- **Leaderboard load time:** `/leaderboard` takes about 12 seconds to show on the dev server (it did before the Season 2
  changes too) although each query answers in under 0.2s. Worth profiling.
