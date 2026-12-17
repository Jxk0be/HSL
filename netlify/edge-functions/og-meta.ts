/**
 * Link previews: match, team, player and recap pages get their own title, description and image in
 * index.html's meta tags, so a link pasted in Discord (or anywhere) shows that page, not the generic
 * site card. Everything else, and anything that fails, gets index.html unchanged.
 */
import { imagePath, previewFor } from '../og/data.ts'
import { shortHash } from '../og/hash.ts'

/** Bump when the card's look changes (or a bad card was served), so Discord fetches every image again. */
const CARD_VERSION = '2'
import { metaFor, rewriteHead } from '../og/meta.ts'

declare const Netlify: { env: { get(key: string): string | undefined } }
interface Context {
  next(): Promise<Response>
}

export default async (req: Request, context: Context): Promise<Response> => {
  const url = new URL(req.url)
  const preview = previewFor(url.pathname)
  if (!preview) return context.next()
  const env = {
    supabaseUrl: Netlify.env.get('VITE_SUPABASE_URL') ?? Netlify.env.get('SUPABASE_URL') ?? '',
    supabaseKey: Netlify.env.get('VITE_SUPABASE_PUBLISHABLE_KEY') ?? Netlify.env.get('SUPABASE_PUBLISHABLE_KEY') ?? '',
  }
  if (!env.supabaseUrl || !env.supabaseKey) return context.next()
  // Start the lookup while the page is fetched.
  const metaP = metaFor(env, preview).catch((err) => {
    console.error('og-meta failed', url.pathname, err)
    return null
  })
  const res = await context.next()
  if (!(res.headers.get('content-type') ?? '').includes('text/html')) return res
  const [html, meta] = await Promise.all([res.text(), metaP])
  const headers = new Headers(res.headers)
  headers.delete('content-length')
  if (!meta) return new Response(html, { status: res.status, headers })
  const site = Netlify.env.get('VITE_SITE_URL') ?? url.origin
  const image = `${site}${imagePath(preview)}?v=${shortHash(CARD_VERSION + meta.title + meta.description)}`
  return new Response(rewriteHead(html, meta, `${site}${url.pathname}`, image), { status: res.status, headers })
}

export const config = {
  path: ['/matches/*', '/teams/*', '/players/*', '/recap/*'],
  excludedPath: ['/players/*/achievements'],
}
