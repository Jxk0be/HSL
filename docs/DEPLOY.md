# Deploying HSL

HSL runs on three services:

| Piece | Where | How it deploys |
|---|---|---|
| Website (Vue) | Netlify | Netlify builds every push to `main` from `netlify.toml` |
| Database, Auth, Storage, cron | Supabase project `scyhqkkyuvtdojxyffzj` | GitHub Actions `deploy` job runs `supabase db push` |
| Discord bot (Edge Functions) | Supabase Edge Functions | GitHub Actions `deploy` job runs `supabase functions deploy` |

The bot is serverless: Discord calls `discord-interactions`, and pg_cron calls `discord-scheduler` every 5 minutes. There is no always-on process to host.

## 1. Every setting and secret

Nothing secret ever goes in a `VITE_` variable: those are compiled into the public website.

### Netlify (Site configuration → Environment variables)

| Name | Value | Notes |
|---|---|---|
| `VITE_SUPABASE_URL` | `https://scyhqkkyuvtdojxyffzj.supabase.co` | Public |
| `VITE_SUPABASE_PUBLISHABLE_KEY` | Supabase → Project Settings → API Keys → publishable key | Public by design; RLS protects the data |
| `VITE_DISCORD_INVITE_URL` | `https://discord.gg/PZsWkKef2s` | Set the invite to never expire in Discord |
| `VITE_SITE_URL` | `https://thehellsentleague.netlify.app` (later your domain) | No trailing slash. Used for share previews |
| `VITE_DISCORD_GUILD_ID` | Same value as `DISCORD_GUILD_ID` (right-click the server → Copy Server ID) | Optional. "Open in Discord" links on Admin → Scheduling |

Node 22 and pnpm (from `package.json` `packageManager`) are picked automatically.

### Supabase Edge Function secrets (Dashboard → Edge Functions → Secrets, or `supabase secrets set`)

| Name | Value | Status |
|---|---|---|
| `DISCORD_APP_ID` | Discord Developer Portal → HSL → Application ID | Set (step 3, Dec 3, 2026) |
| `DISCORD_PUBLIC_KEY` | Developer Portal → General Information → Public Key | Set (step 3) |
| `DISCORD_BOT_TOKEN` | Developer Portal → Bot → Token (about 70 characters, three dot-separated parts; not the OAuth2 Client Secret) | Set (step 3) |
| `DISCORD_GUILD_ID` | Your server ID (Developer Mode → right-click server → Copy Server ID) | Set (step 3) |
| `GEMINI_API_KEY` | Google AI Studio → API keys, on a project **without billing** (so it can't cost anything) | Set (Dec 14, 2026). Used by `read-scoreboard` only |
| `SITE_URL` | Same as `VITE_SITE_URL` | Set to `https://thehellsentleague.netlify.app` (Dec 4, 2026) |
| `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY` | Provided by Supabase automatically | Automatic |

### Supabase Vault (Database → Vault)

| Name | Value | Status |
|---|---|---|
| `discord_sync_url` | `https://scyhqkkyuvtdojxyffzj.supabase.co/functions/v1/discord-sync` | Set (step 3, `supabase/snippets/setup_discord_sync.sql`; the scheduler URL is derived from it) |
| `discord_sync_secret` | Random secret shared by the database and the functions | Set (step 3; generated in the database; never put it in a migration) |

### GitHub (repo → Settings → Secrets and variables → Actions → Secrets tab → **Repository secrets**)

These let GitHub Actions lint the database, apply migrations and deploy the Edge Functions on every push to `main`. Use repository secrets, not environment secrets (the workflow names no environment, so it can't read those), and nothing goes in the Variables tab. Without them CI still typechecks, lints, tests and builds, and skips the database steps. Netlify can't take this job: it only builds the website.

| Name | Value |
|---|---|
| `SUPABASE_ACCESS_TOKEN` | Open https://supabase.com/dashboard/account/tokens (signed in) → **Generate new token**. Copy it at once; it is shown only once. If asked for an expiry, pick none or note the date: CI deploys fail once it expires |
| `SUPABASE_PROJECT_REF` | `scyhqkkyuvtdojxyffzj` |
| `SUPABASE_DB_PASSWORD` | Database password (Project Settings → Database; reset it there if you don't have it) |

### Your computer (`.env` in the repo root and `apps/web/.env.local`; never committed)

`.env`: `SUPABASE_PROJECT_REF`, `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `SUPABASE_SERVICE_ROLE_KEY`, `DISCORD_APP_ID`, `DISCORD_PUBLIC_KEY`, `DISCORD_BOT_TOKEN`, `DISCORD_GUILD_ID` (used by `pnpm commands:register`). `apps/web/.env.local`: the `VITE_` values above. See `.env.example` and `apps/web/.env.example`.

### In the app (Admin → Discord → Channels, owner only)

Channel IDs for the ten bot channels (see `docs/discord-server-text.md`, step 7).

### Discord and login state (step 3, Dec 3, 2026)

- New Discord application "Hell Sent League" (not BIL's). Bot: Server Members Intent on, Message Content and Presence off, Public Bot off. Invited to the HSL server with scopes `bot applications.commands` and permissions integer `361063771154` (View Channels, Manage Roles, Manage Channels, Kick Members, Send Messages, Send Messages in Threads, Create Private Threads, Manage Threads, Manage Messages, Embed Links, Attach Files, Read Message History, Mention Everyone, Move Members, Connect): `https://discord.com/oauth2/authorize?client_id=<DISCORD_APP_ID>&scope=bot+applications.commands&permissions=361063771154`. **Team bans (Dec 17, 2026) also need Ban Members**: give the bot's role Ban Members in Server Settings → Roles (or re-invite with permissions integer `361063771158`, the same list plus Ban Members). Without it a team ban still works on the site and deletes the channels, but the Discord bans fail and are logged on Control center → Discord.
- Interactions Endpoint URL set and verified by Discord; `/ping` answers in the server. 10 guild commands registered (`/ping, /link, /help, /lfg, /8s, /schedule, /reschedule, /preseason, /report, /dispute`).
- All three functions deployed; Edge Function secrets and both Vault secrets set.
- Owner: cowboy27 (via `supabase/snippets/make_owner.sql`). TODO(owner): make the second owner the same way once they have signed in.
- Supabase Auth: Discord provider on (OAuth2 Client ID and Secret from the portal; the app requests `identify email`). Site URL `http://localhost:5174`, Redirect URLs `http://localhost:5174/auth/callback`. At deploy: Site URL `https://thehellsentleague.netlify.app`, and add `https://thehellsentleague.netlify.app/auth/callback` (keep the localhost one).
- Setting the Edge Function secrets without pasting them anywhere: fill `.env`, then `npx supabase secrets set --project-ref scyhqkkyuvtdojxyffzj --env-file .env` (the CLI skips the `SUPABASE_*` lines) and `npx supabase secrets set --project-ref scyhqkkyuvtdojxyffzj SITE_URL=<url>`.

### Database state (step 2, Dec 3, 2026)

The Supabase project (`scyhqkkyuvtdojxyffzj`, "Hell Sent League", us-east-1, Postgres 17, PostgREST 17.1) has every migration applied with `npx supabase db push --remote` from a linked CLI (`npx supabase link --project-ref scyhqkkyuvtdojxyffzj`; the CLI v3 links and pushes with its login token, no database password needed). Every SQL test in `supabase/tests` passes there. Extensions `pg_cron`, `pg_net` (schema `extensions`) and Vault are on; buckets `screenshots` (private), `team-logos`, `season-media`, `map-media` (public) exist with their policies; the 7 pg_cron jobs are scheduled (they do nothing useful until the Vault secrets exist in step 3). The CLI v3 targets the local stack by default: always pass `--remote` (`db push --remote`, `db query --remote=scyhqkkyuvtdojxyffzj -f supabase/tests/<file>.sql`).

Advisor baseline (expected, not to fix): security WARNs for SECURITY DEFINER functions callable by `anon`/`authenticated` (the RPC design: each re-checks permissions) and INFO "RLS enabled, no policy" on the service-role-only tables; performance INFO "unused index" until there is traffic.

## 2. First deploy, in order

1. **GitHub secrets**, then **push** `main`. The `deploy` job applies the migrations if step 2 has not already pushed them.
2. **Netlify:** Add new site → Import from Git → pick the HSL repository. Netlify reads `netlify.toml` (base `/`, build `pnpm --filter web build`, publish `apps/web/dist`). Add the `VITE_` variables, then deploy. Note the site URL.
3. **Point everything at the live URL:**
   - Netlify: set `VITE_SITE_URL` to the site URL and redeploy.
   - Supabase Edge Function secret `SITE_URL`: the same URL.
   - Supabase → Authentication → URL Configuration: **Site URL** = the site URL; **Redirect URLs** add `https://<your-site>/auth/callback` (keep `http://localhost:5174/auth/callback` for local development).
4. **Discord Developer Portal → HSL:**
   - General Information → **Interactions Endpoint URL**: `https://scyhqkkyuvtdojxyffzj.supabase.co/functions/v1/discord-interactions` (Discord sends a test request; it must save without errors). Already set and verified in step 3; it doesn't change at deploy.
   - OAuth2 → Redirects: `https://scyhqkkyuvtdojxyffzj.supabase.co/auth/v1/callback` (Supabase's Discord login callback; already set if login works locally).
5. **Slash commands:** `pnpm commands:register` (from the repo root, with `.env` filled in). Already done in step 3; rerun only if commands changed. It prints `Registered 10 commands: /ping, /link, /help, /lfg, /8s, /schedule, /reschedule, /preseason, /report, /dispute`.
6. **Owner:** log in on the live site with Discord, then run `supabase/snippets/make_owner.sql` in the SQL editor for your account.
7. **Channels:** Admin → Discord → Channels: paste the channel IDs (ten league channels plus the three 8s ones). Then press **Resync Discord** once. The full server setup, in order, is in `docs/discord-server-text.md`.
8. **Check:** Admin → Health shows no errors and every scheduled job as `succeeded` after a few minutes. In Discord, `/ping` answers "HSL bot online."

## 3. Every later deploy

Push to `main`. Netlify rebuilds the site; GitHub Actions runs the checks, applies any new migrations (`supabase db push`) and redeploys the three functions. Pull requests run the same checks without deploying.

- `db push` compares `supabase/migrations` with the remote history, so each local file's version prefix must equal its remote version (migrations applied early with MCP `apply_migration` are then skipped, not re-run). A mismatch fails the `deploy` job.
- Netlify and GitHub Actions run in parallel, so for website code that needs a new migration or function, apply/deploy it first (MCP or the command below) and push afterwards.
- Manual function deploy, if ever needed (from the repo root):

```
npx supabase functions deploy discord-interactions discord-scheduler discord-sync read-scoreboard --no-verify-jwt --project-ref scyhqkkyuvtdojxyffzj --use-api --yes
```

New slash commands or changed command options need `pnpm commands:register` again.

## 4. Security headers

`netlify.toml` sends a strict Content Security Policy. It allows only Supabase (API, Storage, Realtime), GitHub (the rulebook), the Discord avatar CDN and Google Fonts. **If you add a feature that loads anything from another host (an image, an API, an embed), add that host to the CSP first**, or the browser blocks it in production. Stream links open in a new tab, so they need no CSP entry.

## 5. Monitoring

- **Admin → Health:** site errors reported by visitors' browsers (last 30 days), bot errors, Discord posts waiting or retrying, and the status of each scheduled job.
- **Supabase → Edge Functions → Logs** for function details; **Database → Cron Jobs** for job history.
- After a deploy, an open browser tab that can't load new page code reloads itself once.
