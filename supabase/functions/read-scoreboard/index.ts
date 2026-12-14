/**
 * read-scoreboard: reads kills and deaths off a scoreboard screenshot with Gemini's free tier, so
 * the caster stat editor can fill itself in. It never writes anything: the caster checks and saves.
 *
 * POST { match_id, path } with the user's JWT. Allowed for whoever may enter this match's stats
 * (can_enter_stats_for: recusal and claims included). `path` is a screenshot already uploaded for
 * that match. The project's secret key may read any screenshot, with
 * one chosen `model` (used to measure accuracy).
 *
 * Deployed with verify_jwt off like the others; it authenticates here.
 * Secret: GEMINI_API_KEY (Google AI Studio, a project without billing).
 */
import { encodeBase64 } from 'jsr:@std/encoding@1/base64'
import { adminClient } from '../_shared/supabase.ts'
import { geminiRequest, isCasterShot, MODELS, parseReply } from './scoreboard.ts'

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, 'Content-Type': 'application/json' } })
/** Problems the caster can act on come back as 200 so the site can show the message. */
const problem = (error: string) => json({ ok: false, error })

/** Per model, so a slow first one still leaves the second its turn. */
const TIMEOUT_MS = 15_000

function isServiceKey(token: string): boolean {
  if (token === Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')) return true
  try {
    return Object.values(JSON.parse(Deno.env.get('SUPABASE_SECRET_KEYS') ?? '{}')).includes(token)
  } catch {
    return false
  }
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS })
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405)

  const key = Deno.env.get('GEMINI_API_KEY')?.trim()
  const token = req.headers.get('Authorization')?.replace(/^Bearer\s+/i, '') ?? ''
  if (!token) return json({ error: 'unauthorized' }, 401)
  let body: { match_id?: unknown; path?: unknown; model?: unknown }
  try {
    body = await req.json()
  } catch {
    return json({ error: 'bad request' }, 400)
  }
  const matchId = String(body?.match_id ?? '')
  const path = String(body?.path ?? '')

  const db = adminClient()
  const service = isServiceKey(token)
  if (!service) {
    if (!isCasterShot(path, matchId)) return json({ error: 'bad request' }, 400)
    const { data } = await db.auth.getUser(token)
    if (!data.user) return json({ error: 'unauthorized' }, 401)
    const { data: allowed } = await db.rpc('can_enter_stats_for', { p_user_id: data.user.id, p_match_id: matchId })
    if (allowed !== true) return json({ error: 'You can’t enter stats for this match.' }, 403)
  }
  if (!key) return problem('Scoreboard reading isn’t set up yet (GEMINI_API_KEY is missing).')

  const { data: file, error } = await db.storage.from('screenshots').download(path)
  if (error || !file) return problem('That screenshot couldn’t be opened. Upload it again.')
  const request = JSON.stringify(
    geminiRequest(encodeBase64(await file.arrayBuffer()), path.endsWith('.jpg') ? 'image/jpeg' : 'image/webp'),
  )

  let limited = false
  const models = service && typeof body.model === 'string' ? [body.model] : MODELS
  for (const model of models) {
    try {
      const res = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'x-goog-api-key': key },
        body: request,
        signal: AbortSignal.timeout(TIMEOUT_MS),
      })
      if (!res.ok) {
        limited ||= res.status === 429
        console.error(`${model} answered ${res.status}:`, (await res.text()).slice(0, 500))
        continue
      }
      const reply = await res.json()
      const board = parseReply(reply)
      return board ? json({ ok: true, board, model: reply.modelVersion ?? model }) : problem('No scoreboard with player rows found in that screenshot.')
    } catch (err) {
      console.error(`${model} failed:`, err instanceof Error ? err.message : err)
    }
  }
  return problem(
    limited
      ? 'The free reading limit is used up for now. Try again in a minute; if it keeps saying this, it resets overnight. You can still type the numbers in.'
      : 'The scoreboard reader isn’t answering right now. Try again, or type the numbers in.',
  )
})
