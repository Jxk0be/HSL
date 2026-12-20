/**
 * Map veto I/O: keeps one live post per veto up to date, pings the team on the clock and shows the
 * lineup in both team channels when it's done. Called by discord-sync (veto_changed, sent by the
 * database on every change), the veto buttons and the scheduler (safety net). Several calls can
 * overlap: posts are claimed in bot_events, and a run that drew an old version draws again.
 *   veto:<start>           the live post (match channel, else one per team channel)
 *   veto_turn:<start>:<n>  the ping for turn n
 *   veto_maps:<start>      the lineup in a team channel, when the live post is in a match channel
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { deleteMessage, discordErrorCode, editMessage, sendMessage, UNKNOWN_CHANNEL, UNKNOWN_MESSAGE, type MessagePayload } from './discord.ts'
import { claimEvent, findEvent, loadMatch, recordEvent, releaseEvent } from './match_data.ts'
import { stoppedMessage, turnPing, turnTeam, vetoMessage, type BotVeto } from './veto_messages.ts'

/** The message or its channel was deleted. */
export const isGone = (err: unknown) => [UNKNOWN_CHANNEL, UNKNOWN_MESSAGE].includes(discordErrorCode(err) ?? -1)

export async function loadBotVeto(db: SupabaseClient, matchId: string): Promise<BotVeto | null> {
  const [{ data: v, error }, { data: steps, error: e2 }, match] = await Promise.all([
    db.from('map_vetoes').select('*').eq('match_id', matchId).maybeSingle(),
    db.from('map_veto_steps').select('position, team_id, action, mode_id, map_number, map_id, value, auto, by_staff').eq('match_id', matchId).order('position'),
    loadMatch(db, matchId),
  ])
  if (error || e2) throw error ?? e2
  if (!v || !match) return null
  const { data: managers, error: e3 } = await db
    .from('team_members')
    .select('team_id, profile:profiles(discord_id)')
    .in('team_id', [match.home.id, match.away.id])
    .eq('role', 'manager')
    .is('left_at', null)
  if (e3) throw e3
  const team = (t: typeof match.home) => ({
    id: t.id,
    name: t.name,
    tag: t.tag,
    channelId: t.channelId,
    captainDiscordIds: [
      ...new Set([
        ...t.captainDiscordIds,
        // deno-lint-ignore no-explicit-any
        ...(managers ?? []).filter((m: any) => m.team_id === t.id).map((m: any) => m.profile?.discord_id as string | null).filter((x): x is string => Boolean(x)),
      ]),
    ],
  })
  return {
    matchId,
    home: team(match.home),
    away: team(match.away),
    seconds: v.seconds,
    turns: v.steps,
    pool: v.pool,
    chooserTeamId: v.chooser_team_id,
    coinFlip: v.coin_flip,
    teamAId: v.team_a_id,
    status: v.status,
    position: v.position,
    endsAt: v.step_ends_at,
    paused: v.paused_at !== null,
    lineup: v.lineup,
    played: steps ?? [],
    startedAt: v.started_at,
    version: v.version,
  }
}

/** The channel both teams share for this match: its own, or the preseason pair's. */
async function sharedChannel(db: SupabaseClient, matchId: string): Promise<string | null> {
  const [m, p] = await Promise.all([
    db.from('matches').select('discord_match_channel_id, discord_match_channel_closed_at').eq('id', matchId).maybeSingle(),
    db.from('preseason_pairings').select('discord_channel_id').eq('match_id', matchId).maybeSingle(),
  ])
  if (m.error || p.error) throw m.error ?? p.error
  return (m.data?.discord_match_channel_closed_at ? null : m.data?.discord_match_channel_id) ?? p.data?.discord_channel_id ?? null
}

/** Edits the claimed post, or makes it (again, if it was deleted by hand). `edit: false` only makes it. */
export async function putPost(db: SupabaseClient, matchId: string, teamId: string | null, kind: string, channelId: string, payload: MessagePayload, edit = true) {
  const ev = await findEvent(db, matchId, teamId, kind)
  if (ev) {
    // Claimed by a run that is still sending it: that run re-reads the veto afterward.
    if (!edit || !ev.discord_channel_id || !ev.discord_message_id) return
    try {
      await editMessage(ev.discord_channel_id, ev.discord_message_id, payload)
      return
    } catch (err) {
      if (!isGone(err)) throw err
      await releaseEvent(db, ev.id)
    }
  }
  const id = await claimEvent(db, matchId, teamId, kind)
  if (id === null) return
  try {
    const msg = await sendMessage(channelId, payload)
    await recordEvent(db, id, channelId, msg.id)
  } catch (err) {
    await releaseEvent(db, id)
    throw err
  }
}

/**
 * Old turn pings are deleted, posts of earlier vetoes of this match lose their buttons. `old` only
 * picks what is older than this run's view: an overlapping run may already be a turn or a veto ahead.
 */
async function tidy(db: SupabaseClient, matchId: string, old: (kind: string, sentAt: string) => boolean) {
  const { data, error } = await db
    .from('bot_events')
    .select('id, kind, sent_at, discord_channel_id, discord_message_id')
    .eq('match_id', matchId)
    .like('kind', 'veto%')
    .not('discord_message_id', 'is', null)
  if (error) throw error
  for (const ev of data ?? []) {
    if (!old(ev.kind, ev.sent_at)) continue
    try {
      if (ev.kind.startsWith('veto_turn:')) await deleteMessage(ev.discord_channel_id, ev.discord_message_id)
      else await editMessage(ev.discord_channel_id, ev.discord_message_id, stoppedMessage())
    } catch (err) {
      if (!isGone(err)) throw err
    }
    // The claim stays, so the same turn is never pinged twice.
    await db.from('bot_events').update({ discord_message_id: null }).eq('id', ev.id)
  }
}

/** Brings Discord in line with a match's veto. */
export async function syncVeto(db: SupabaseClient, matchId: string, siteUrl: string): Promise<void> {
  for (let round = 0; round < 5; round++) {
    const loaded = Date.now()
    const v = await loadBotVeto(db, matchId)
    if (!v) return await tidy(db, matchId, (_, sentAt) => new Date(sentAt).getTime() < loaded)
    const key = Math.floor(new Date(v.startedAt).getTime() / 1000)
    const shared = await sharedChannel(db, matchId)
    const teams = [v.home, v.away].filter((t) => t.channelId)
    const targets = shared ? [{ teamId: null, channelId: shared }] : teams.map((t) => ({ teamId: t.id, channelId: t.channelId! }))
    const post = vetoMessage(v, siteUrl)
    await Promise.all(targets.map((t) => putPost(db, matchId, t.teamId, `veto:${key}`, t.channelId, post)))

    const turn = `veto_turn:${key}:${v.position}`
    if (v.status === 'running' && !v.paused) {
      const ping = turnPing(v, siteUrl)
      // Without a shared channel only the team on the clock hears about it.
      const mine = shared ? targets : targets.filter((t) => t.teamId === turnTeam(v).id)
      await Promise.all(mine.map((t) => putPost(db, matchId, t.teamId, turn, t.channelId, ping, false)))
    }
    if (v.status === 'done' && shared) {
      await Promise.all(teams.map((t) => putPost(db, matchId, t.id, `veto_maps:${key}`, t.channelId!, post)))
    }
    await tidy(db, matchId, (kind) => {
      const [what, start, n] = kind.split(':')
      if (Number(start) !== key) return Number(start) < key
      return what === 'veto_turn' && (v.status === 'done' || Number(n) < v.position)
    })

    const { data: now, error } = await db.from('map_vetoes').select('version').eq('match_id', matchId).maybeSingle()
    if (error) throw error
    if (now?.version === v.version) return
  }
}

/** Scheduler safety net: running vetoes, and ones that changed in the last 15 minutes. */
export async function runVetoPosts(db: SupabaseClient, siteUrl: string, onError: (matchId: string, err: unknown) => Promise<void>): Promise<number> {
  const since = new Date(Date.now() - 15 * 60_000).toISOString()
  const { data, error } = await db.from('map_vetoes').select('match_id').or(`status.eq.running,updated_at.gte.${since}`)
  if (error) throw error
  for (const r of data ?? []) await syncVeto(db, r.match_id, siteUrl).catch((err) => onError(r.match_id, err))
  return data?.length ?? 0
}
