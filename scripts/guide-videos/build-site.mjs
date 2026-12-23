/** Builds the site into dist/ with a made-up backend address, so a recording can't reach the real one. */
import { spawnSync } from 'node:child_process'
import path from 'node:path'
import { API, DIST, SITE } from './backend.mjs'

const web = path.join(import.meta.dirname, '../../apps/web')
const env = { ...process.env, VITE_SUPABASE_URL: API, VITE_SUPABASE_PUBLISHABLE_KEY: 'sb_publishable_mock', VITE_SITE_URL: SITE, VITE_DISCORD_INVITE_URL: 'https://discord.gg/PZsWkKef2s' }
const r = spawnSync(process.execPath, [path.join(web, 'node_modules/vite/bin/vite.js'), 'build', '--outDir', DIST, '--emptyOutDir'], { cwd: web, env, stdio: 'inherit' })
process.exit(r.status ?? 1)
