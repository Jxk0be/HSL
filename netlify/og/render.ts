/**
 * Draws a preview card to PNG (Node: the og-image Function, and the local check script). Fonts, the
 * emblem and resvg's wasm are read from disk once per cold start; remote images (logos, avatars) are
 * fetched and inlined, and dropped when they're too big, slow or in a format satori can't draw.
 */
import { readFile } from 'node:fs/promises'
import { createRequire } from 'node:module'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import satori from 'satori'
import { initWasm, Resvg } from '@resvg/resvg-wasm'
import { HEIGHT, WIDTH, matchCard, playerCard, teamCard, type Assets, type El, type Images } from './card.ts'
import { loadMatch, loadPlayer, loadTeam, type Env, type PreviewKind } from './data.ts'

/** Netlify puts included files under the function root; locally they're next to this file. */
async function readAsset(rel: string, origin?: string): Promise<Buffer> {
  const here = (() => {
    try {
      return fileURLToPath(new URL('.', import.meta.url))
    } catch {
      return null
    }
  })()
  const candidates = [here && join(here, rel), join(process.cwd(), 'netlify/og', rel), join('/var/task/netlify/og', rel)].filter(Boolean) as string[]
  for (const p of candidates) {
    try {
      return await readFile(p)
    } catch {
      // Try the next place.
    }
  }
  return fromSite(origin, rel.split('/').pop() ?? rel, `og asset not found: ${rel}`)
}

/**
 * Where bundling put a file isn't predictable on Netlify (pnpm links, included_files), so the same
 * files are also served by the site under /og-assets/ (apps/web/public/og-assets) and fetched once
 * per cold start when they aren't on disk. The SPA fallback answers a missing file with index.html,
 * hence the HTML check.
 */
async function fromSite(origin: string | undefined, name: string, notFound: string): Promise<Buffer> {
  if (!origin) throw new Error(notFound)
  const res = await fetch(new URL(`/og-assets/${name}`, origin), { signal: AbortSignal.timeout(8000) })
  if (!res.ok || (res.headers.get('content-type') ?? '').includes('text/html')) throw new Error(`${notFound} (and /og-assets/${name} answered ${res.status})`)
  return Buffer.from(await res.arrayBuffer())
}

async function readWasm(origin?: string): Promise<Buffer> {
  const tries: string[] = []
  try {
    tries.push(createRequire(import.meta.url).resolve('@resvg/resvg-wasm/index_bg.wasm'))
  } catch {
    // Bundled: fall back to the included file.
  }
  tries.push(join(process.cwd(), 'netlify/node_modules/@resvg/resvg-wasm/index_bg.wasm'), '/var/task/netlify/node_modules/@resvg/resvg-wasm/index_bg.wasm')
  for (const p of tries) {
    try {
      return await readFile(p)
    } catch {
      // Next.
    }
  }
  // Keep this name in step with the installed @resvg/resvg-wasm version (the JS and wasm must match).
  return fromSite(origin, 'resvg-2.6.2.wasm', 'resvg wasm not found')
}

type Setup = { fonts: { name: string; data: Buffer; weight: 600 | 700 | 800 }[]; assets: Assets }
let ready: Promise<Setup> | null = null
function setup(origin?: string): Promise<Setup> {
  ready ??= (async () => {
    const [wasm, display, display600, mono, emblem] = await Promise.all([
      readWasm(origin),
      readAsset('fonts/display-800.woff', origin),
      readAsset('fonts/display-600.woff', origin),
      readAsset('fonts/mono-700.woff', origin),
      readAsset('emblem.png', origin),
    ])
    await initWasm(wasm)
    return {
      fonts: [
        { name: 'Display', data: display, weight: 800 as const },
        { name: 'Display', data: display600, weight: 600 as const },
        { name: 'Mono', data: mono, weight: 700 as const },
      ],
      assets: { emblem: `data:image/png;base64,${emblem.toString('base64')}` },
    }
  })().catch((e) => {
    ready = null
    throw e
  })
  return ready
}

const MAX_IMAGE = 3_000_000

type Sharp = typeof import('sharp')
let sharpLib: Promise<Sharp | null> | null = null
async function toPng(buf: Buffer): Promise<Buffer | null> {
  sharpLib ??= import('sharp').then((m) => m.default as unknown as Sharp).catch(() => null)
  const sharp = await sharpLib
  if (!sharp) return null
  try {
    return await sharp(buf).resize(400, 400, { fit: 'inside', withoutEnlargement: true }).png().toBuffer()
  } catch {
    return null
  }
}

/** A remote image as a data URI, or null: PNG, JPEG, GIF or WebP, anything else is dropped. */
export async function inlineImage(url: string | null | undefined): Promise<string | null> {
  if (!url || !/^https:\/\//.test(url)) return null
  try {
    // Discord avatars come as WebP unless asked for PNG.
    const u = new URL(url)
    if (u.hostname.endsWith('discordapp.com') || u.hostname.endsWith('discordapp.net')) {
      u.pathname = u.pathname.replace(/\.(webp|gif)$/i, '.png')
      u.searchParams.set('size', '256')
    }
    const res = await fetch(u, { signal: AbortSignal.timeout(3000) })
    if (!res.ok) return null
    const buf = Buffer.from(await res.arrayBuffer())
    if (buf.length > MAX_IMAGE) return null
    const type =
      buf[0] === 0x89 && buf[1] === 0x50 ? 'image/png'
      : buf[0] === 0xff && buf[1] === 0xd8 ? 'image/jpeg'
      : buf[0] === 0x47 && buf[1] === 0x49 ? 'image/gif'
      : buf.subarray(0, 4).toString('latin1') === 'RIFF' && buf.subarray(8, 12).toString('latin1') === 'WEBP' ? 'image/webp'
      : null
    if (!type) return null
    // resvg can't draw WebP, and big uploads slow the render: everything goes through sharp as a
    // small PNG (first frame of an animation).
    const png = await toPng(buf)
    if (png) return `data:image/png;base64,${png.toString('base64')}`
    return type === 'image/webp' ? null : `data:${type};base64,${buf.toString('base64')}`
  } catch {
    return null
  }
}

/** The card for a preview, or null when its record doesn't exist. */
export async function buildCard(env: Env, p: PreviewKind, assets: Assets): Promise<El | null> {
  if (p.kind === 'match') {
    const m = await loadMatch(env, p.id)
    if (!m) return null
    const [home, away] = await Promise.all([inlineImage(m.home.logoUrl), inlineImage(m.away.logoUrl)])
    return matchCard(m, assets, { [m.home.id]: home, [m.away.id]: away })
  }
  if (p.kind === 'team' || p.kind === 'team-recap') {
    const t = await loadTeam(env, p.id)
    if (!t) return null
    const images: Images = { [t.team.id]: await inlineImage(t.team.logoUrl) }
    return teamCard(t, assets, images, p.kind === 'team-recap')
  }
  const pl = await loadPlayer(env, p.id, p.kind === 'player-recap' ? p.seasonId : undefined)
  if (!pl) return null
  return playerCard(pl, assets, { [pl.id]: await inlineImage(pl.avatarUrl) }, p.kind === 'player-recap')
}

/** Renders a card to PNG bytes. `origin` (the site) is where to fetch fonts and wasm missing from disk. */
export async function renderPng(card: (assets: Assets) => Promise<El | null>, origin?: string): Promise<Uint8Array | null> {
  const { fonts, assets } = await setup(origin)
  const el = await card(assets)
  if (!el) return null
  // satori's types want a React element; our plain { type, props } objects are what it reads.
  const svg = await satori(el as unknown as Parameters<typeof satori>[0], { width: WIDTH, height: HEIGHT, fonts: fonts.map((f) => ({ ...f, style: 'normal' as const })) })
  return new Resvg(svg, { fitTo: { mode: 'width', value: WIDTH } }).render().asPng()
}
