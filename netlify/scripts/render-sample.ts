/**
 * Renders link preview cards from live data to PNG files, to check the look before deploying.
 *   pnpm --filter netlify-og exec tsx scripts/render-sample.ts <outDir> <path> [<path> …]
 * Paths are site paths (/matches/<id>, /teams/<id>, /players/<id>, /recap/<season>/player/<id>).
 * Reads VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY from apps/web/.env.local.
 */
import { readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { previewFor } from '../og/data.ts'
import { metaFor } from '../og/meta.ts'
import { buildCard, renderPng } from '../og/render.ts'

const envFile = readFileSync(join(import.meta.dirname, '../../apps/web/.env.local'), 'utf8')
const read = (k: string) => envFile.match(new RegExp(`^${k}=(.*)$`, 'm'))?.[1]?.trim() ?? ''
const env = { supabaseUrl: read('VITE_SUPABASE_URL'), supabaseKey: read('VITE_SUPABASE_PUBLISHABLE_KEY') }

const [out, ...paths] = process.argv.slice(2)
for (const [i, path] of paths.entries()) {
  const p = previewFor(path)
  if (!p) {
    console.log(`${path}: no preview`)
    continue
  }
  const t = Date.now()
  const [png, meta] = await Promise.all([renderPng((a) => buildCard(env, p, a)), metaFor(env, p)])
  if (!png) {
    console.log(`${path}: not found`)
    continue
  }
  const file = join(out!, `card-${i}.png`)
  writeFileSync(file, png)
  console.log(`${path} → ${file} (${Date.now() - t} ms)\n  ${meta?.title}\n  ${meta?.description}`)
}
