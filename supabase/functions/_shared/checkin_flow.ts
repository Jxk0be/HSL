/**
 * Player check-in I/O: one live post per match time in the matchup channel (bot_events kind
 * `ci:<match time>`), redrawn on every change (discord-sync `checkin_changed`, sent by the database).
 * It pings nobody: the "Match time set" notice above it just did.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { checkinPost, movedPost, uncheckedAlert, type CheckinState, type UncheckedPlayer } from './checkin_messages.ts'
import { editMessage } from './discord.ts'
import { findEvent, loadMatch, releaseEvent } from './match_data.ts'
import { isGone, putPost } from './veto_flow.ts'

const HOUR = 3600_000

export async function loadCheckin(db: SupabaseClient, matchId: string): Promise<CheckinState | null> {
  const { data, error } = await db.rpc('checkin_state', { p_match_id: matchId })
  if (error) throw error
  return data as CheckinState | null
}

/** Brings the match's check-in post in line with who is in. */
export async function syncCheckin(db: SupabaseClient, matchId: string, siteUrl: string): Promise<void> {
  const { data, error } = await db.from('matches').select('discord_match_channel_id, discord_match_channel_closed_at').eq('id', matchId).maybeSingle()
  if (error) throw error
  if (!data?.discord_match_channel_id || data.discord_match_channel_closed_at) return
  let s = await loadCheckin(db, matchId)
  // Players can press while a post is being edited: draw again until nothing changed meanwhile.
  for (let round = 0; s && round < 5; round++) {
    const m = await loadMatch(db, matchId)
    if (!m) return
    const kind = `ci:${s.key}`
    // A match that is over never gets its first post.
    if (s.open || (await findEvent(db, matchId, null, kind))) {
      await putPost(db, matchId, null, kind, data.discord_match_channel_id, checkinPost(m, s, siteUrl))
    }
    const now = await loadCheckin(db, matchId)
    if (now?.key === s.key) await closeOld(db, matchId, kind)
    if (JSON.stringify(now) === JSON.stringify(s)) return
    s = now
  }
}

/** Posts of earlier match times lose their buttons, and their claim: the match may move back. */
async function closeOld(db: SupabaseClient, matchId: string, current: string) {
  const { data, error } = await db
    .from('bot_events')
    .select('id, discord_channel_id, discord_message_id')
    .eq('match_id', matchId)
    .like('kind', 'ci:%')
    .neq('kind', current)
    .not('discord_message_id', 'is', null)
  if (error) throw error
  for (const ev of data ?? []) {
    await editMessage(ev.discord_channel_id, ev.discord_message_id, movedPost()).catch((err) => {
      if (!isGone(err)) throw err
    })
    await releaseEvent(db, ev.id)
  }
}

/**
 * Scheduler: posts check-ins whose channel opened later or whose update got lost, closes them once the
 * match starts, and once an hour redraws them all (someone may have left the team).
 */
export async function runCheckins(db: SupabaseClient, siteUrl: string, now: number, onError: (matchId: string, err: unknown) => Promise<void>): Promise<number> {
  const { data, error } = await db
    .from('matches')
    .select('id, scheduled_at')
    .in('status', ['scheduled', 'checkin_open'])
    .eq('time_tbd', false)
    .not('schedule_by', 'is', null)
    .not('discord_match_channel_id', 'is', null)
    .is('discord_match_channel_closed_at', null)
    .gte('scheduled_at', new Date(now - HOUR / 4).toISOString())
  if (error) throw error
  if (!data?.length) return 0
  const { data: posted, error: e2 } = await db.from('bot_events').select('match_id, kind').in('match_id', data.map((m) => m.id)).like('kind', 'ci:%')
  if (e2) throw e2
  const has = new Set((posted ?? []).map((e) => `${e.match_id}:${e.kind}`))
  const hourly = new Date(now).getUTCMinutes() < 5
  const due = data.filter((m) => {
    const start = Date.parse(m.scheduled_at)
    return hourly || start <= now || !has.has(`${m.id}:ci:${Math.floor(start / 1000)}`)
  })
  for (const m of due) await syncCheckin(db, m.id, siteUrl).catch((err) => onError(m.id, err))
  return due.length
}

/** #admin-only: posts, updates or settles the alert about players who weren't checked in. */
export async function syncUnchecked(db: SupabaseClient, matchId: string, siteUrl: string, adminChannel: string | null, staffRole: string | null): Promise<void> {
  const [{ data, error }, m] = await Promise.all([db.rpc('sheet_unchecked_players', { p_match_id: matchId }), loadMatch(db, matchId)])
  if (error) throw error
  if (!m || !adminChannel) return
  const players = (data ?? []) as UncheckedPlayer[]
  const kind = 'unchecked_admin'
  if (!players.length && !(await findEvent(db, matchId, null, kind))) return
  await putPost(db, matchId, null, kind, adminChannel, uncheckedAlert(m, players, siteUrl, staffRole))
}

/** Discord ids by profile id, for pinging the players a team still needs. */
export async function discordIdsOf(db: SupabaseClient, userIds: string[]): Promise<Map<string, string>> {
  if (!userIds.length) return new Map()
  const { data, error } = await db.from('profiles').select('id, discord_id').in('id', userIds)
  if (error) throw error
  return new Map((data ?? []).filter((p) => p.discord_id).map((p) => [p.id as string, p.discord_id as string]))
}
