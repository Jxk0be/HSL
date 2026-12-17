/**
 * Link preview images: GET /og/<kind>/<ids>.png draws a 1200×630 card for a match, team, player or
 * season recap from live data (see netlify/og). The page's meta tags (og-meta edge function) point
 * here with ?v=<hash of the title and description>, so a new score or record gets a new URL and
 * Discord and other sites fetch a fresh image.
 */
import { previewForImage } from '../og/data.ts'
import { buildCard, renderPng } from '../og/render.ts'

declare const Netlify: { env: { get(key: string): string | undefined } }

const env = () => ({
  supabaseUrl: Netlify.env.get('VITE_SUPABASE_URL') ?? Netlify.env.get('SUPABASE_URL') ?? '',
  supabaseKey: Netlify.env.get('VITE_SUPABASE_PUBLISHABLE_KEY') ?? Netlify.env.get('SUPABASE_PUBLISHABLE_KEY') ?? '',
})

/** The site-wide card, with a header saying why (visible with `curl -I`, so a fallback can be told apart). */
function fallback(req: Request, why: string): Response {
  return new Response(null, {
    status: 302,
    headers: { Location: new URL('/og.png', req.url).toString(), 'Cache-Control': 'no-cache', 'X-Og-Fallback': why.replace(/[^\x20-\x7e]/g, '?').slice(0, 200) },
  })
}

export default async (req: Request): Promise<Response> => {
  const preview = previewForImage(new URL(req.url).pathname)
  if (!preview) return new Response('Not found', { status: 404 })
  const e = env()
  if (!e.supabaseUrl || !e.supabaseKey) {
    console.error('og-image: VITE_SUPABASE_URL / VITE_SUPABASE_PUBLISHABLE_KEY are not set for Functions')
    return fallback(req, 'missing-env')
  }
  try {
    const png = await renderPng((assets) => buildCard(e, preview, assets), new URL(req.url).origin)
    if (!png) return new Response('Not found', { status: 404, headers: { 'Cache-Control': 'public, max-age=60' } })
    return new Response(png as Uint8Array<ArrayBuffer>, {
      headers: {
        'Content-Type': 'image/png',
        // Browsers keep it briefly; Netlify's CDN keeps it longer (the ?v= in the URL changes with the data).
        'Cache-Control': 'public, max-age=600',
        'Netlify-CDN-Cache-Control': 'public, durable, s-maxage=3600, stale-while-revalidate=86400',
      },
    })
  } catch (err) {
    console.error('og-image failed', preview, err)
    // Fall back to the site-wide card rather than a broken image.
    return fallback(req, `error: ${err instanceof Error ? err.message : String(err)}`)
  }
}

export const config = { path: '/og/*' }
