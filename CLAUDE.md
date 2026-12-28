# Hell Sent League (HSL): core rules and index

Website and serverless Discord bot for Hell Sent League (HSL), a competitive Call of Duty: Modern Warfare 4 league.
This file holds the rules that apply to every task. How each feature works, and why, is in `docs/app/`.

**Before changing a feature, read its file in `docs/app/` (index at the bottom).** They hold owner decisions, traps and test files that the code doesn't show.

**Keep this file short (under 25 KB).** After a change, update the matching `docs/app/` file. Add something here only if it applies to most tasks, or if missing it could break the live site. Older docs that say "see CLAUDE.md" mean `docs/app/`.

## Working here
- Write all copy (site, bot, docs, database errors) in American English. The match status value stays `cancelled` in the database and code.
- After each task: run typecheck and lint, and list what to test by hand.
- Never create a branch or merge unless the owner asks.
- Pushing to `main` goes live: Netlify builds the site by itself, and CI applies migrations and deploys the Edge Functions. New columns must reach the database before the site reads them.
- **Never run SQL tests on the live project** (they took the site down on Dec 22, 2026). Replay the migrations in PGlite or the local Supabase stack, then run the test file: it must print ALL TESTS PASSED.
- Never touch the BIL project (`lluwzpwiybvgnsimpwey`, same Supabase account, the app this one was copied from). Always name HSL's ref: `scyhqkkyuvtdojxyffzj`.
- Never commit secrets or `import/` (raw CSVs, art sources).
- A new "Recent changes" entry in `rules/rulebook.md` **pings @everyone** in Discord after the deploy. Add one for every rule change, all of one release in one push, and keep `rules/discord-summary.md` in step.
- When a rule, page or bot message shown in a guide changes, update that guide's steps and video (`docs/app/pages.md`).
- The site and bot never link to or fetch from GitHub.

## Commands
```
pnpm install
pnpm dev                 # http://localhost:5174 (Node 22.13+)
pnpm typecheck && pnpm lint && pnpm test && pnpm build
pnpm test:functions      # Deno tests for the Edge Functions
pnpm db:types            # regenerate types after every migration
pnpm commands:register   # after changing slash commands
npx supabase db push --remote
npx supabase functions deploy discord-interactions discord-scheduler discord-sync read-scoreboard --no-verify-jwt --project-ref scyhqkkyuvtdojxyffzj --use-api --yes
```
The Supabase CLI targets the local stack unless you pass `--remote`. Redeploy every function that imports a changed `_shared` file. The last three commands change the live project or server.

## Repo layout (pnpm workspaces)
- `apps/web`: Vue 3, strict TypeScript, Vite, Tailwind CSS v4, Vue Router, Pinia, supabase-js.
  - `src/config/site.ts` league copy and nav; `src/content/` page copy; `src/lib/` pure, tested rules; `src/composables/` data access; `src/stores/` session and user only; `src/types/database.ts` generated.
  - `/dev/ui` (dev builds only) shows every primitive and sample league components.
- `supabase/`: `migrations/`, `functions/` (Deno; shared code in `_shared/`), `tests/` (SQL).
- `rules/rulebook.md`: source of truth for rule text, bundled into the site at build time. `rules/discord-summary.md`: the short version the bot posts.
- `netlify/`: link previews. `scripts/`: one-off `tsx` scripts and the guide videos.
- `docs/DEPLOY.md`: every setting and secret. Site: https://thehellsentleague.netlify.app

## Code conventions
- Vue: `<script setup lang="ts">` only, typed `defineProps` / `defineEmits`. Components never import `supabase`: data goes through composables that return typed refs plus `loading` (starts true) and `error`.
- No `any` unless a comment justifies it. Put rules in pure `lib/` files with tests.
- Tailwind only, with the `@theme` tokens in `main.css`. No component libraries: use and extend `src/components/ui`.
- Many rules exist in Postgres, the site (`lib/`) and the bot (`_shared/`). Change every copy together.
- Data-driven pages wait with `useReady()` and `UiLoadGate` / `UiLoader`; no skeletons.
- Times: UTC `timestamptz` in the database, league math in America/New_York (`lib/time.ts`, `_shared/time.ts`), shown in the viewer's time with `LeagueTime`. Pick match times with `UiDateTimePicker`.
- Wrap `localStorage` / `sessionStorage` in try/catch.
- Every page must work at 375px with no sideways scroll. Grids with breakpoint columns also need `grid-cols-1`. Also check 1024 and 1440, signed in, when touching the header.
- Accessible: labels, visible focus, keyboard-friendly modals, reduced motion.
- A new external host must be added to the CSP in `netlify.toml`.
- A new public page goes in `navGroups` in `config/site.ts`.

## Look ("Bone & Ash", details in `docs/app/design.md`)
- Ink background, ash surfaces, bone text, one gold accent. Gold fills only for live, the one key action on a screen, and focus rings. Green and clay only for results and status. No red, no stripes, never BIL's look.
- Big Shoulders Display for headings, Manrope for text, `tnum` on every score and stat. Sharp corners with one `chamfer`.
- Team banners only through `TeamBanner`, never cropped. Never use map images as a background on Home.
- Matches are always drawn with `MatchCard`.

## Database rules
- Every permission is enforced in Postgres (RLS or SECURITY DEFINER functions); UI checks are only for convenience. RLS is on for every table.
- SECURITY DEFINER functions always `set search_path = ''` and fully qualify names.
- Migrations are additive, `supabase/migrations/<version>_<name>.sql`. Never edit an applied one. The file's version must equal the remote version. Run the security advisors after schema changes (baseline in `docs/app/project-setup.md`).
- **Never add a second foreign key between two tables that already have one**, and no table whose primary key is made of foreign keys to two related tables: PostgREST embeds fail (PGRST201), which broke the live site twice.
- A new column on `profiles` or `disputes` is invisible until you grant it, and a missing grant breaks the whole profile load. Never `select('*')` there.
- Policies on tables anon can read must not call the permission helpers.
- **Never add triggers for XP, achievements, pick'em or awards on matches, stats or 8s tables.** They're worked out from the results.
- Player stats come from `stat_lines()` only; build new aggregates on it. Preseason and `matches.counted = false` never count. Playoffs count like any other match: never split stats by stage.
- Season-scope anything about "on a team". Anything that counts a team's players skips `role = 'manager'`. `teams.captain_id` can be null. Check both co-captain columns, or use `is_captain_of`.
- `matches.scheduled_at` is only a placeholder while `time_tbd` is true. Read a match's own `best_of`. With 2+ divisions there are several `playoff_brackets` rows per season.
- Same-timing triggers run in name order, and some names depend on it.
- New staff-editable tables get the `audit_staff_change()` trigger, and new private columns go in `audit_strip()`. `audit_log` is append-only, so test rows can never be removed.
- Every storage bucket needs a select policy matching its delete policy. Remove replaced files with `removePublicFiles()`.

## Roles and privacy
- Stored role → label (always through `roleLabel()` / `role_label()`): `owner` = **Admin** (everything), `admin` = **Staff** (no seasons, settings, divisions, roles, schedule building or Discord settings), `integrity` = **Integrity Director** (Player Integrity only), `caster` = **Caster**. `is_owner()` = Admin; `is_admin()` = Admin or Staff. In these docs "owner" as a role means Admin.
- **Recusal:** Staff and Casters can never take staff actions on a match or team they're on. Admins are exempt. Enforce it in Postgres with `can_staff_match` / `can_staff_team`.
- Every staff write is in the public audit log. Keep `docs/roles-audit.md` in step when adding a staff gate.
- Never show emails, Discord ids, dispute evidence, application answers or private reasons publicly. Discord names are for signed-in viewers only: never select `discord_username` in a query that can run signed out.
- Captains never see the other team's report before the match is settled. Nobody, Admins included, can read an award ballot.

## Discord bot
- No gateway: Edge Functions answer interactions, `discord-sync` applies changes, `discord-scheduler` runs every 5 minutes. All set `verify_jwt = false` and authenticate in code.
- The service role bypasses RLS, so re-check permissions with `permissionsFor()`. Use the `_as(actor, …)` SQL functions shared with the site.
- Claim every automatic post first (`bot_events`, `announcement_posts`), since runs can overlap.
- Role syncs must throw on any failed read, never treat it as "no team". Don't list channels in per-user paths (tight rate limit).
- Anything waiting on Staff posts in #admin-only through `withAdminPing`. Message builders are pure and tested. Modals hold 5 inputs at most.

## League facts
- `rules/rulebook.md` is the truth for rules. NA only; Season 1 was free, **$25 per team from Season 2**, paid before approval. The app never takes money.
- **Never mention league prizes, payouts or cash.** Only a tournament's own prize pool may appear.
- Never mention an age limit, a controller-only rule, a roster-change limit or a 24-hour roster rule: none exist.
- Rosters: 4 starters, 3 subs, optional manager, up to 2 co-captains. Invite-only, one team per player per season.
- Season 2: two divisions, HSL Ascension (Crimson 2 to Iridescent) and HSL Genesis (Gold to Crimson 1); 6 weeks, best of 5. Division names, filters and tabs show only with 2+ divisions.
- **`matches.schedule_by` is the switch for Season 2's match week** (Wednesday deadline, player check-in, early veto, no-show reports). Null means the older rules (Season 1, preseason, playoffs).
- Season 2's playoffs are TBD: `site.playoffsTbd` and `PLAYOFFS_TBD` change together with the rulebook. The code still builds a top 8 bracket when a division's last regular match settles.
- Captains report map scores only. Kills and deaths come from casters.
- Modes, maps and GAs are data: never hard-code them.
- Old names kept on purpose, never shown to users: `hal.*`, `hal:` storage keys, `hal-*` / `bil-*` cron jobs, `x-hal-sync-secret`. Don't rename them.

## Index: `docs/app/`
| File | Covers |
|---|---|
| `project-setup.md` | Infrastructure, CI, production, monitoring, test setup, what changed from BIL |
| `league-rules.md` | Season format, rosters, match day, reporting and integrity rules, entry fee |
| `divisions-and-ranks.md` | Season 2 divisions, placements, rank gate, Crimson tiers |
| `playoffs.md` | Brackets, champions per division, playoff scheduling and channels |
| `scheduling.md` | Match week, time proposals, deadlines, reschedules, availability poll, scheduling desk, match channels |
| `match-week.md` | Player check-in, map veto (early and live), no-shows |
| `preseason.md` | Invites, pairings, proposals |
| `teams.md` | Creating and bringing back teams, managers, applications, payment, invites, emergency subs, recruiting, transactions, bans, overhaul, team pages |
| `players.md` | Auth, onboarding, profiles, player pages, directory, free agents, /lfg, compare |
| `calling-cards.md` | Built-in, uploaded, leveled and exclusive cards |
| `achievements.md` | XP, levels, achievements, unlock news, trophy case |
| `reporting-and-stats.md` | Reports, /report, standings, leaderboards, stats, records, recaps |
| `casters.md` | Caster section, stat sheets, reading scoreboards, broadcasts, overlay, Watch |
| `match-pages.md` | Match cards and page, comments, mentions, notifications, DMs, preview, VOD review |
| `eights.md` | 8s queue, votes, Elo, tiers |
| `events.md` | Pick'em, tournaments, season awards |
| `scrims.md` | Scrim finder: /scrims, #scrims, private scrim channels |
| `roles-and-admin.md` | Roles, control center, audit log, disputes, analysis, Player Integrity, alerts, season admin |
| `seasons.md` | Season hub and phase, ending a season, CSV import, imported players |
| `discord.md` | Channels, live boards, commands, role sync, scheduler, announcements, recap post, guides |
| `design.md` | Look, tokens, primitives, logo, loading, layout, nav, search, soldier art |
| `pages.md` | Home, dashboard, routing, rules page, guides, link previews |
| `database.md` | Conventions, helpers, recusal, column grants, storage, public functions |

Plans and history: `docs/after-season1-playoffs.md` (what's left for Season 2), `docs/season2-match-week-plan.md`, `docs/season2-divisions-plan.md`, `docs/season2-features-plan.md`, `docs/map-veto-plan.md`, `docs/achievements-levels-plan.md`, `docs/IMPORT.md`, `docs/discord-server-text.md`.
