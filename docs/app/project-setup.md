# Project setup: history, repo, infrastructure, production, commands

Moved from `CLAUDE.md` on Dec 28, 2026. Where two notes disagree, the newer date wins.

## Overview

Website and serverless Discord bot for Hell Sent League (HSL), a competitive Call of Duty: Modern Warfare 4 league.
This file is the only context future sessions get. Keep it complete and update it when a decision changes.
This app is a copy of the Blackhat Invitational League (BIL) app, made in Dec 2026 and changed as listed in "Differences from BIL". The step-by-step build plan is the HSL build guide (`docs/new-league/build-guide.html` in the BIL repo, kept outside this repo); each step's prompt starts with "Read CLAUDE.md first". Step 1 (copy and rebrand) is done; the later steps (Supabase, Discord, roles, design, reporting, caster stats, leaderboard, scheduling desk, CSV import, server setup, deploy) update this file as they land.

## Differences from BIL (the app this was copied from)

- Roles: the database keeps staff_roles values owner / admin / caster, plus integrity (Dec 8, 2026). The site and bot label them Admin (owner: everything, several allowed), Staff (admin: everything except seasons, season settings, divisions, user roles and Discord settings), Integrity Director (integrity: only the Player Integrity tab) and Caster. Use roleLabel() for every label. Discord roles: "HSL Admin" (owner rows), "HSL Staff" (owner and admin rows; this is the role used for staff channel access and admin pings) and "HSL Caster".
- Scheduling: unchanged from BIL (team-scheduled weeks, /schedule, /reschedule, matchup channels Monday 12:00 AM ET, Sunday 7 PM ET deadline). Added: Admin → Scheduling desk (all match times, proposals, reschedule requests; set time, extend deadline, forfeit one team or both through a confirm drawer). Double forfeits are regular season only.
- Captain reports: map scores (mode, map, score per map) and the series winner only. Screenshots optional. No player stats from captains. Double entry compares maps only. A lone report stands after 24h with or without screenshots. Discord /report can submit the whole report.
- Player stats come only from casters: per map, per player (any Discord server member or registered player), kills and deaths, plus optional scoreboard screenshots and a VOD link, entered in the Caster section (/caster). Stats count once the match result is confirmed. Leaderboard columns: Player, Team, Maps Played, Kills, Deaths, K/D, Win % (map win %).
- Caster section: /caster for casters, Admin and Staff. Public /casters lists casters and shows live streams.
- Unregistered people are tracked by Discord ID (server_members cache, needs the Server Members Intent). Their stats and imported roster spots attach to their profile when they first sign in.
- Season 1 began on the old site and was imported from its CSV export (step 11): `imported_players` (most have no Discord ID; Admins link them to accounts) and `imported_map_stats`. Imported teams may have no captain until one is linked or picked.
- New design system (see the Web app section); BIL's look must not be reused.

Build status: step 1 (copy and rebrand), step 2 (Supabase project set up, all migrations and SQL tests green), step 3 (new Discord application and bot, Discord login on localhost), step 4 (Admin / Staff / Caster roles, see Roles) step 5 (the "Bone & Ash" design system, shell and brand files; see Look/Tokens/Layout/Logo) and step 6 (every page and its components restyled to Bone & Ash, in five commits: landing/home/dashboard, season/matches/match/maps/watch, teams/players/leaderboard/8s/rules, profile/calling cards/report/match cards, control center/audit log) step 7 (captains report map scores only; see "Reporting and stats", "Match reporting" and "/report") step 8 (the caster section, caster stats and the server member cache; see "Caster section and caster stats") step 9 (every player stat comes from caster stats; see "Stats from caster stats") step 10 (Admin → Scheduling desk; see "Scheduling desk") and step 11 (the old site's season imported from CSV; see "CSV import") are done. No page uses red, stripes or the old accent-as-decoration any more; page behavior, props and data access were not changed in step 6. Everything below "Web app (as built)" and "Database (as built)" otherwise still describes the BIL behavior this app started from until the later steps change it and update this file. Where those sections say "owner" they mean the stored role (Admin); "admin"/"admins" means Admin + Staff (`is_admin()`).

Write all copy (site, bot messages, docs, database error messages) in American English: color, canceled, favorite, honorable, -ize. The match status value stays `cancelled` in the database and code.

## Repo layout (pnpm workspaces)

- `apps/web`: Vue 3 + TypeScript (strict, `noUncheckedIndexedAccess`) + Vite + Tailwind CSS v4 (`@tailwindcss/vite`, tokens in `@theme` in `src/assets/main.css`) + Vue Router + Pinia + `@supabase/supabase-js`.
  - `src/config/site.ts`: site config and league copy (name, Discord invite, rulebook repo). Don't hard-code copy in components.
  - `src/lib/supabase.ts`: the single Supabase client. `src/composables/`: data access. `src/stores/`: Pinia (session/user only).
  - `src/types/database.ts`: generated Supabase types.
- `supabase/`: Supabase CLI project. Migrations in `supabase/migrations`, Edge Functions in `supabase/functions` (shared code in `supabase/functions/_shared`), seed in `supabase/seed.sql`.
- `rules/rulebook.md`: the league rulebook, the source of truth for rule text, rendered by the site's Rules page. `rules/discord-summary.md`: its short version, which the bot keeps posted in #rules.
- `scripts/`: one-off Node/TS scripts (for example, Discord slash command registration). Run with `tsx`. `scripts/guide-videos` records the videos on /guides.
- `netlify/` (workspace package `netlify-og`): link previews on Netlify (see "Link previews"). `functions/og-image.mts`, `edge-functions/og-meta.ts`, shared code in `og/`.
- `.env.example` (root: scripts, CLI, Discord secrets) and `apps/web/.env.example` (browser-safe `VITE_*` values). No real secrets in git.

## Infrastructure

- Supabase project: ref `scyhqkkyuvtdojxyffzj` ("Hell Sent League", us-east-1, Postgres 17, PostgREST 17.1), URL `https://scyhqkkyuvtdojxyffzj.supabase.co`. Step 2 (Dec 3, 2026) pushed every migration and all SQL tests pass there. Never touch the BIL project (`lluwzpwiybvgnsimpwey`, the same Supabase account, so always name the ref explicitly).
  Schema work goes through the CLI (preferred: `npx supabase db push --remote`, so the file's version is the remote version) or the Supabase MCP with `project_id` `scyhqkkyuvtdojxyffzj` (`apply_migration` stamps its own version: rename the local file to match). Keep each local migration file's version prefix equal to the version in the remote migration history. The CLI (v3) is linked with its login token (no database password stored) and targets the local stack unless you pass `--remote`. **Run SQL tests on a local copy, never on the live project** (owner, Dec 22, 2026: several at once took the site down): replay the migrations in PGlite or the local Supabase stack, then the test file (each must print ALL TESTS PASSED). In PGlite `account_actions`, `comment_votes`, `delete_team` and `division_discord_roles` fail only because parts of Supabase are missing.
  Browser key: the publishable key (`sb_publishable_…`, in `apps/web/.env.local` and root `.env`, both gitignored); the service role key is pasted by the owner. Types (`pnpm db:types`) come out in the newer generator format (`ComputedFields`, `NonNullable<Json>`, `Args: Record<PropertyKey, never>`).
  Advisor baseline: SECURITY DEFINER WARNs (anon/authenticated can execute) are the RPC design; "RLS enabled, no policy" INFO is the service-role-only tables; "unused index" INFO until there's traffic. Anything else is new and gets fixed.
- Hosting: Netlify (SPA). Site URL: https://thehellsentleague.netlify.app (deployed Dec 4, 2026; `VITE_SITE_URL` and the `SITE_URL` function secret are set to it, no trailing slash). The GitHub repo can be private: nothing on the site or in the bot links to it or fetches from it.
- Discord server invite: `VITE_DISCORD_INVITE_URL` = https://discord.gg/PZsWkKef2s (set to never expire).
- Discord application and bot (step 3, Dec 3, 2026): a new application "Hell Sent League" (never BIL's). Server Members Intent on (Message Content off), not a public bot, in the HSL server with permissions integer `361063771154` (invite URL and the permission list in `docs/DEPLOY.md`). Interactions Endpoint URL `https://scyhqkkyuvtdojxyffzj.supabase.co/functions/v1/discord-interactions` verified; all three functions deployed; Edge Function secrets `DISCORD_APP_ID`, `DISCORD_PUBLIC_KEY`, `DISCORD_BOT_TOKEN`, `DISCORD_GUILD_ID`, `SITE_URL` (`http://localhost:5174` until deploy) and Vault `discord_sync_url` / `discord_sync_secret` are set; 10 guild commands registered. No channel ids yet (step 12), so channel posts are skipped until then.
- Supabase Auth: Discord provider on, scopes `identify email` (requested by the app). Site URL should be https://thehellsentleague.netlify.app with redirects `https://thehellsentleague.netlify.app/auth/callback` and `http://localhost:5174/auth/callback` (Dashboard → Authentication → URL Configuration; owner sets it).
- Brand accent for the new design system (build step 5): #D5A945 (gold).

## League

- Legacy internal names, kept on purpose (migrations and tests depend on them; never show them to users): `hal.*` transaction settings flags (`hal.internal`, `hal.no_audit`, `hal.team_delete`, `hal.esub_player`), `halEmbed`, `HAL_WIN`/`HAL_LOSS`, `HalWordmark.vue`, the `%HAL_SITE_URL%` placeholder in index.html, `hal:` localStorage keys, every migration file name, SQL function/trigger/cron job names (`hal-*` and `bil-*` pg_cron jobs), the `x-hal-sync-secret` header, and the `hal-web` / `hal-web-npx` launch configs.
- BIL text in applied migrations is overridden by migration `hsl_relabel` (step 2): the audit feed labels system actions "HSL bot" (`audit_summary` / `audit_log_public`) and `rank_block_reason()` says HSL, matching `lib/validation/profile.ts`. Older migration files still contain the BIL wording; never edit them.

## Web app (as built)

- Owner bootstrap: run `supabase/snippets/make_owner.sql` once after your first login.
- Production (step 23):
  - `netlify.toml` (repo root): `pnpm --filter web build` → `apps/web/dist`, the link preview functions (`[functions]` in `netlify/functions`, esbuild, sharp and resvg-wasm external), SPA fallback, security headers and a strict CSP (Supabase incl. wss, raw.githubusercontent.com, api.github.com, Discord CDN, Google Fonts), immutable `/assets/*`. **Any new external host must be added to the CSP.**
  - `.github/workflows/ci.yml`: PRs and pushes run typecheck, lint, unit tests, build, Deno tests and `supabase db lint`; pushes to `main` run `supabase db push` and deploy all four functions. `verify_jwt = false` for all four lives in `supabase/config.toml`.
  - `docs/DEPLOY.md` lists every setting and secret (Netlify `VITE_*`, Edge Function secrets, Vault, GitHub secrets, in-app channel IDs) and the first-deploy order.
  - Monitoring: `src/lib/errorReporter.ts` sends uncaught errors (max 5 distinct per page, off in dev) to `log_client_error()` → `client_errors` (rate-limited, pruned after 30 days by pg_cron); stale route chunks after a deploy reload once per site version (`isStaleChunk` knows each browser's wording, `claimReload`; tested). `/admin/health` (Admins only) uses `admin_health()`: site errors, bot errors, outbox backlog, cron job status. `__APP_RELEASE__` is the build's short commit.
  - Sharing: Open Graph/Twitter tags in `index.html` with `%HAL_SITE_URL%` filled from `VITE_SITE_URL` at build time; `public/og.png` (1200×630), `apple-touch-icon.png`, `icon-192/512.png`, `site.webmanifest`.
  - Tests: `supabase/tests/client_errors_test.sql`.
- Test seasons: only one active season can exist, so tests reuse it (forced to `signups` inside the rolled-back block). On an empty database (no running season, no owner, no Vault secrets) every test creates what it needs inside its rolled-back block: a `signups` season, an owner (`admin_test`), dummy `discord_sync_*` Vault secrets (`account_actions_test`, `delete_team_test`). Test players need `cod_rank` (Gold–Crimson) to count as complete profiles, and a "site" write needs `request.jwt.claims` set, since a write with no user counts as internal (`is_internal()`). `supabase/tests/free_agents_test.sql` covers the board, privacy and posts.

## Database (as built)

- Tests: `supabase/tests/rules_test.sql` runs in one rolled-back block and must end with `ALL TESTS PASSED`. Run it locally after changing rules or policies.

## Commands

```
pnpm install
pnpm dev          # web app at http://localhost:5174 (needs Node ≥ 22.13; Vite 8 and pnpm 11)
pnpm typecheck && pnpm lint && pnpm test && pnpm build
pnpm db:types     # regenerate Supabase types (needs `supabase login`)
pnpm import:csv   # step 11 CSV import, dry run (add --apply to write; see docs/IMPORT.md)
```
After each task: run typecheck and lint, and list what to test manually.
