/**
 * discord-sync: makes Discord roles and team channels match the database.
 *
 * Callers:
 *  - Postgres triggers via pg_net (header x-hal-sync-secret = Vault discord_sync_secret)
 *    actions: team_sync, team_removed, user_sync (team_approved/team_renamed/member_joined/
 *    member_left/staff_role_changed/free_agent_changed are accepted as aliases).
 *    divisions_sync {removed_role_id}: a division was added, renamed or deleted in a running season.
 *    champions_sync: make the champion roles of ended seasons and give them out (season_cleanup and
 *    full_resync do it too).
 *  - The owner's buttons on Admin → Discord (Supabase user JWT; owner only): full_resync, and
 *    post_guides (posts or refreshes the pinned channel guides).
 *  - season_cleanup {season_id}: queued by admin_end_season (secret), re-queued by itself and the
 *    scheduler until finished, or rerun by an Admin from Control center → Season (owner JWT).
 *  - Any admin from Admin → Announcements: announcements_preview, announcement_post, and
 *    announcement_custom (pasted text posted as an announcement embed).
 *
 * Deployed with verify_jwt off because pg_net can't send a JWT; both paths authenticate here.
 * Secrets: DISCORD_BOT_TOKEN, DISCORD_APP_ID (= the bot's user id), DISCORD_GUILD_ID.
 */
import { adminClient } from '../_shared/supabase.ts'
import { postAllGuides, siteUrl } from './guides.ts'
import { postAnnouncementNow, postCustomAnnouncement, previewAnnouncements } from '../_shared/announcement_flow.ts'
import type { AnnouncementKey } from '../_shared/announcements.ts'
import { banTeamFromDiscord, emptyStats, ensureSettings, fullResync, kickFromDiscord, logError, removeTeamDiscord, stripLeagueRoles, syncChampions, syncDivisions, syncTeam, syncUser, type SyncEnv } from './sync.ts'
import { advanceMatch, bumpQueueBoard, postMissingMatches } from '../_shared/eights_flow.ts'
import { loadChannels, loadStaffRoleId } from '../_shared/match_data.ts'
import { syncPoll } from '../_shared/availability_flow.ts'
import { syncCheckin } from '../_shared/checkin_flow.ts'
import { announceNoShow } from '../_shared/no_show_flow.ts'
import { handleInviteEvent } from '../_shared/invite_flow.ts'
import { syncVeto } from '../_shared/veto_flow.ts'
import { syncCaster } from '../_shared/caster_flow.ts'
import { syncScrim } from '../_shared/scrim_flow.ts'
import { syncServerMembers } from '../_shared/members_sync.ts'
import { runSeasonCleanup } from './season_cleanup.ts'

declare const EdgeRuntime: { waitUntil(p: Promise<unknown>): void } | undefined

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, 'Content-Type': 'application/json' } })

const ALIASES: Record<string, string> = {
  team_approved: 'team_sync',
  team_renamed: 'team_sync',
  member_joined: 'user_sync',
  member_left: 'user_sync',
  staff_role_changed: 'user_sync',
  free_agent_changed: 'user_sync',
}

/** Actions the owner can run from the site (everything else is trigger-only). */
const OWNER_ACTIONS = ['full_resync', 'post_guides', 'season_cleanup']
/** Actions any admin (or the owner) can run from Admin → Announcements. */
const ADMIN_ACTIONS = ['announcements_preview', 'announcement_post', 'announcement_custom']
/** Admin, Staff or Caster (the Caster section's "Refresh members"). */
const CASTER_ACTIONS = ['refresh_members']

let cachedSecret: { value: string | null; at: number } | null = null
async function syncSecret(): Promise<string | null> {
  if (cachedSecret && Date.now() - cachedSecret.at < 5 * 60_000) return cachedSecret.value
  const { data } = await adminClient().rpc('discord_sync_secret')
  cachedSecret = { value: typeof data === 'string' ? data : null, at: Date.now() }
  return cachedSecret.value
}

/** Constant-time string comparison. */
function safeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false
  let diff = 0
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i)
  return diff === 0
}

/** The signed-in caller's user id when they are the owner (or, with adminOk, any admin). */
async function staffCaller(req: Request, adminOk: boolean): Promise<string | null> {
  const jwt = req.headers.get('Authorization')?.replace(/^Bearer\s+/i, '')
  if (!jwt) return null
  const db = adminClient()
  const { data } = await db.auth.getUser(jwt)
  if (!data.user) return null
  const { data: ok } = adminOk
    ? await db.rpc('is_admin_for', { p_user_id: data.user.id })
    : await db.rpc('has_role_for', { p_user_id: data.user.id, p_role: 'owner' })
  return ok === true ? data.user.id : null
}

/** The signed-in caller's user id when they are Admin, Staff or Caster. */
async function statsCaller(req: Request): Promise<string | null> {
  const jwt = req.headers.get('Authorization')?.replace(/^Bearer\s+/i, '')
  if (!jwt) return null
  const db = adminClient()
  const { data } = await db.auth.getUser(jwt)
  if (!data.user) return null
  const [{ data: admin }, { data: caster }] = await Promise.all([
    db.rpc('is_admin_for', { p_user_id: data.user.id }),
    db.rpc('has_role_for', { p_user_id: data.user.id, p_role: 'caster' }),
  ])
  return admin === true || caster === true ? data.user.id : null
}

/** Out of time but not finished: call this function again (a fresh run with a fresh time budget). */
async function continueCleanup(seasonId: string): Promise<void> {
  const url = Deno.env.get('SUPABASE_URL')
  const secret = await syncSecret()
  if (!url || !secret) return // the scheduler nudges it on its next pass
  await fetch(`${url}/functions/v1/discord-sync`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-hal-sync-secret': secret },
    body: JSON.stringify({ action: 'season_cleanup', season_id: seasonId }),
  }).catch((err) => console.error('season cleanup continue failed', err))
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS })
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405)

  let body: Record<string, unknown>
  try {
    body = await req.json()
  } catch {
    return json({ error: 'bad request' }, 400)
  }
  const action = ALIASES[String(body.action)] ?? String(body.action)

  const secret = req.headers.get('x-hal-sync-secret')
  const expected = await syncSecret()
  const internal = Boolean(secret && expected && safeEqual(secret, expected))
  let caller: string | null = null
  if (!internal) {
    const allowed = OWNER_ACTIONS.includes(action) || ADMIN_ACTIONS.includes(action)
    caller = CASTER_ACTIONS.includes(action) ? await statsCaller(req) : allowed ? await staffCaller(req, ADMIN_ACTIONS.includes(action)) : null
    if (!caller) return json({ error: 'unauthorized' }, 401)
  }

  // Admin → Announcements: preview every season announcement, or post one now.
  if (action === 'announcements_preview') {
    return json({ ok: true, ...(await previewAnnouncements(adminClient(), siteUrl())) })
  }
  if (action === 'announcement_post') {
    try {
      const error = await postAnnouncementNow(adminClient(), String(body.key) as AnnouncementKey, {
        by: caller ?? '',
        everyone: body.everyone === true,
        siteUrl: siteUrl(),
      })
      return json(error ? { ok: false, error } : { ok: true }, error ? 400 : 200)
    } catch (err) {
      await logError(adminClient(), action, body, err)
      return json({ ok: false, error: err instanceof Error ? err.message : String(err) }, 500)
    }
  }

  if (action === 'announcement_custom') {
    try {
      const error = await postCustomAnnouncement(adminClient(), String(body.text ?? ''), {
        by: caller ?? '',
        everyone: body.everyone === true,
      })
      return json(error ? { ok: false, error } : { ok: true }, error ? 400 : 200)
    } catch (err) {
      await logError(adminClient(), action, { everyone: body.everyone === true }, err)
      return json({ ok: false, error: err instanceof Error ? err.message : String(err) }, 500)
    }
  }

  const guildId = Deno.env.get('DISCORD_GUILD_ID')
  const botUserId = Deno.env.get('DISCORD_APP_ID')
  if (!guildId || !botUserId) return json({ error: 'DISCORD_GUILD_ID / DISCORD_APP_ID not set' }, 500)
  const env: SyncEnv = { db: adminClient(), guildId, botUserId }

  // Owner-triggered full resync: run it and return the counts.
  if (action === 'full_resync') {
    try {
      const stats = await fullResync(env)
      return json({ ok: true, stats })
    } catch (err) {
      await logError(env.db, action, body, err)
      return json({ ok: false, error: err instanceof Error ? err.message : String(err) }, 500)
    }
  }

  // Caster section → Refresh members: re-read the whole server member list now.
  if (action === 'refresh_members') {
    try {
      const members = await syncServerMembers(env.db, guildId)
      return json({ ok: true, members })
    } catch (err) {
      await logError(env.db, action, {}, err)
      return json({ ok: false, error: err instanceof Error ? err.message : String(err) }, 500)
    }
  }

  if (action === 'post_guides') {
    try {
      const stats = await postAllGuides(env.db)
      return json({ ok: true, stats })
    } catch (err) {
      await logError(env.db, action, body, err)
      return json({ ok: false, error: err instanceof Error ? err.message : String(err) }, 500)
    }
  }

  // Season cleanup: in the background; while unfinished, this function calls itself to carry on.
  if (action === 'season_cleanup') {
    const seasonId = String(body.season_id ?? '')
    if (!/^[0-9a-f-]{36}$/i.test(seasonId)) return json({ error: 'season_id required' }, 400)
    if (caller) {
      // An Admin asked to run it again: start over (only for a season that has ended).
      const { data: ok } = await env.db.rpc('season_cleanup_reset', { p_season_id: seasonId })
      if (ok !== true) return json({ ok: false, error: 'That season has not ended.' }, 400)
    }
    const cleanup = (async () => {
      try {
        const run = await runSeasonCleanup(env, seasonId)
        if (run.claimed && !run.done && run.counts.errors === 0) await continueCleanup(seasonId)
      } catch (err) {
        await logError(env.db, action, body, err)
      }
    })()
    if (typeof EdgeRuntime !== 'undefined') EdgeRuntime.waitUntil(cleanup)
    else await cleanup
    return json({ ok: true, queued: action }, 202)
  }

  // Trigger calls: acknowledge immediately, do the work in the background.
  const work = (async () => {
    const stats = emptyStats()
    try {
      switch (action) {
        case 'team_sync': {
          const settings = await ensureSettings(env)
          await syncTeam(env, String(body.team_id), settings, stats)
          break
        }
        case 'team_removed':
          await removeTeamDiscord(
            env,
            (body.role_id as string) ?? null,
            (body.channel_id as string) ?? null,
            (body.voice_channel_id as string) ?? null,
          )
          break
        case 'user_sync': {
          const settings = await ensureSettings(env, undefined, { needCategory: false })
          await syncUser(env, String(body.user_id), settings, stats)
          break
        }
        case 'divisions_sync': {
          const settings = await ensureSettings(env, undefined, { needCategory: false })
          await syncDivisions(env, settings, stats, (body.removed_role_id as string) ?? null)
          break
        }
        case 'champions_sync': {
          const settings = await ensureSettings(env, undefined, { needCategory: false })
          await syncChampions(env, settings, stats)
          break
        }
        case 'team_banned': {
          const settings = await ensureSettings(env)
          await banTeamFromDiscord(env, String(body.team_id), settings, stats)
          break
        }
        case 'kick_member':
          await kickFromDiscord(env, String(body.discord_id), (body.user_id as string) ?? null, (body.reason as string) ?? null)
          break
        case 'user_removed': {
          const settings = await ensureSettings(env, undefined, { needCategory: false })
          await stripLeagueRoles(env, String(body.discord_id), settings)
          break
        }
        case 'eights_tick':
        case 'eights_changed':
        case 'eights_votes_closed': {
          // pg_cron (eights_tick, every 15s): redraw 8s matches whose vote closed or whose draft pick
          // timed out and move players once their teams are final, then keep the queue post the
          // newest message in #lf-8s (someone may have chatted). The other two names are older.
          const channels = await loadChannels(env.db)
          for (const id of (body.match_ids as string[] | undefined) ?? []) {
            await advanceMatch(env.db, id, channels).catch((err) => logError(env.db, action, { match_id: id }, err))
          }
          // Console only, like the bump below: this runs every 15s.
          await postMissingMatches(env.db, channels).catch((err) => console.error('8s missing match post failed', err))
          if (channels.eights) {
            // Not logged to discord_sync_errors: this runs every 15s and would flood it. The
            // scheduler's 5-minute board pass runs the same bump and logs a failure there.
            await bumpQueueBoard(env.db, channels.eights).catch((err) => console.error('8s queue board failed', err))
          }
          break
        }
        case 'invite_sent':
          // A team invited a player: DM them now (the scheduler retries if this fails).
          await handleInviteEvent(env.db, 'team_invite_sent', String(body.invite_id), siteUrl())
          break
        case 'availability_changed':
          // Someone answered a match's availability poll.
          await syncPoll(env.db, String(body.match_id), siteUrl())
          break
        case 'checkin_changed':
          // A player checked in or took it back, or the match got a new time.
          await syncCheckin(env.db, String(body.match_id), siteUrl())
          break
        case 'no_show_changed': {
          // A captain reported a no-show, or Staff overturned it (the scheduler retries from the outbox).
          const [channels, staffRole] = await Promise.all([loadChannels(env.db), loadStaffRoleId(env.db)])
          await announceNoShow(env.db, String(body.report_id), String(body.event), siteUrl(), channels.admin, staffRole)
          break
        }
        case 'veto_changed':
          // A map veto started, moved on or was changed by staff: redraw its posts.
          await syncVeto(env.db, String(body.match_id), siteUrl())
          break
        case 'caster_changed':
          // A caster claimed or dropped a match: its claim post and the teams' match channel.
          await syncCaster(env.db, String(body.match_id), siteUrl())
          break
        case 'scrim_changed':
          // A scrim was posted, taken or called off: its #scrims post and the teams' private channel.
          await syncScrim(env.db, String(body.scrim_id), await loadChannels(env.db), siteUrl())
          break
        case 'audit_log':
          // Posting audit entries to #audit-log is a later step.
          break
        default:
          throw new Error(`unknown action ${action}`)
      }
    } catch (err) {
      await logError(env.db, action, body, err)
    }
  })()
  if (typeof EdgeRuntime !== 'undefined') EdgeRuntime.waitUntil(work)
  else await work
  return json({ ok: true, queued: action }, 202)
})
