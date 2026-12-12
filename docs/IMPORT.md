# Importing the old site's season (CSV)

HSL's first season started on the old site (hellsentleague.netlify.app). Step 11 imports its CSV export into this app: the season, teams, rosters, results and player stats. The CSVs hold personal data: **never commit them**. The `import/` folder is gitignored.

## Run it

1. Copy the export (`*_rows.csv`) into `import/` at the repo root.
2. Check that the root `.env` has `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY`.
3. Dry run. It builds the payload, prints a summary and warnings, then runs the whole import inside the database and rolls it back:
   ```
   pnpm import:csv
   ```
4. Apply:
   ```
   pnpm import:csv --apply
   ```
   Use `--dir <folder>` to read the CSVs from somewhere else.
5. In Control center → Discord, run **Full resync** so the bot creates the team roles and channels. Discord sync and bot posts are muted while importing, so no old results are posted to #results.

Running it again changes nothing. The payload's checksum is stored in `import_batches` ("already applied"), and every row has a stable key in `import_keys` (`season:1`, `team:3`, `player:42`, `match:12`, `stat:301`). If the CSVs change, only rows with new keys are added; existing rows are never updated.

## What it imports

| Old site | HSL | Notes |
| --- | --- | --- |
| `teams` | `teams` | Active teams are approved and inactive teams are removed (they keep their results). Teams that never played and have no players (Barons Celadon) are skipped. Forfeit counts carry over. Teams start with no captain (`imported_at` is set). |
| `players` | `imported_players` | All 105 players. Rostered = active starter or substitute on an active team. The Activision ID comes from claim requests and free agent profiles; the Discord ID comes from player profiles through account links. |
| `team_captains` | `imported_players.is_captain` | The captain of their own (active) team. They become captain when their account is linked. |
| `matches`, `match_forfeits` | `matches` | Season 1, one division (Premier), regular season. Week 1 starts Mon Nov 16, 2026. Each match gets a time inside its week (from when it was entered, between Monday 6 PM and Sunday 6 PM ET, at least 2 hours apart per team), the Sunday 7 PM deadline, and a confirmed admin result or a forfeit (`outcome` is the winning side; `double` = double forfeit). |
| `maps` | `match_maps` | "Hijacked" → Hijack, "Search and Destroy" → Search & Destroy. Maps are imported as played, even when they break today's fixed mode order or map pool (the dry run lists them). |
| `player_map_stats` | `imported_map_stats` | Kills and deaths per player per map, for the team they played for. Lines with 0 kills and 0 deaths are dropped (the old site had no data for them). |

Not imported: roster events, captain and staff activity, captain roster requests, the public free agent view, staff rows and logos (they live on the old site).

## Afterwards: identity and captains

Most old players have no Discord ID, so they can't be matched to an account automatically.

- **Players with a Discord ID** (7) are linked automatically when they sign in (`profiles_claim_imported` trigger) or at import time if they already have an account.
- **Everyone else**: an Admin or Staff member links them on **Control center → Imported players** (`/admin/imported`) once they've signed in. Linking:
  - gives the account the player's stats;
  - puts them on their imported team with the same role (as a sub if the captain has filled the starter spots since). Their joined date is the import time, so they're eligible for check-in right away;
  - makes them captain if they were the team's captain and the team has none.

  If they can't join the roster (already on another team, a staff-only account, a full roster), they're still linked and the reason is saved in the row's note.
- **Unclaimed players hold their roster spot**: `team_open_spots` and the roster caps count them, so a captain can't fill the spot. Staff can free it on **Control center → Content → Teams → Roster** (`admin_remove_imported_player`): the player's row and stats stay, but linking them later won't put them back on the team.
- **Duplicates**: rows that look like the same person are flagged. Snow and LickMyLoadoutFoo, and Rome and Rico, are the same person according to the old site. VoltZ and Voltz_, Hozay and JKRZ X HOZAY, and Cowboy and cowboy27 have similar names. **Merge…** moves the stats from one row to the other and removes the duplicate. It's refused if both rows played the same map.
- **Captains**: teams whose captain isn't in the export are listed under "Teams without a captain". Once someone from the roster has signed in and been linked, pick them as captain there (`admin_set_team_captain`).
- Each link, merge and captain choice writes a public audit line. The import itself writes one summary line ("HSL bot imported Season 1 from the old site: …").

The public team page lists unclaimed players under "Waiting to sign in" (`team_imported_players`).

## Stats

`stat_lines()` reads `imported_map_stats` next to the caster stats, so the leaderboard, player pages, team stats, the match page and player of the week include them. An unclaimed player's key is `i:<imported id>`: they show on the leaderboard with no profile link. Once linked, their key becomes the profile id and their stats merge with any caster stats. Imported matches are kept off the casters' "Stats needed" queue.

## Database

Migration `20261204210000_csv_import` (and fixes `…211000`, `…212000`):
- Tables:
  - `import_batches` and `import_keys`: service role only.
  - `imported_players` and `imported_map_stats`: Admin and Staff can read them; nobody writes to them directly. Both have audit triggers.
- `teams.imported_at`. `teams.captain_id` is nullable, but only for imported teams (check `teams_captain_required`).
- The flags:
  - `hal.import` mutes `discord_sync_enqueue` and `enqueue_notification`.
  - `hal.import_claim` lets a claim skip the roster lock in `team_members_guard`.
- `import_apply(payload, apply)` (service role) does the work in `import_run`. A dry run raises SQLSTATE `HSL01` with the counts inside a subtransaction, so everything rolls back.

Test: `supabase/tests/csv_import_test.sql` (16 checks).
