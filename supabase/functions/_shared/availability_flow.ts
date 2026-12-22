/**
 * Availability poll I/O: one post per match in its matchup channel (bot_events kind 'avail'), redrawn
 * on every answer (discord-sync `availability_changed`) and closed once a time is agreed. Nobody is
 * pinged: the channel's intro just was.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { pollClosedMessage, pollMessage, type PollState } from './availability_messages.ts'
import { editMessage } from './discord.ts'
import { findEvent } from './match_data.ts'
import { isGone, putPost } from './veto_flow.ts'

const KIND = 'avail'

export async function loadPoll(db: SupabaseClient, matchId: string): Promise<PollState | null> {
  const { data, error } = await db.rpc('availability_state', { p_match_id: matchId })
  if (error) throw error
  return data as PollState | null
}

/** Brings the post in line with the answers. `edit: false` only posts a missing one. */
export async function syncPoll(db: SupabaseClient, matchId: string, siteUrl: string, edit = true): Promise<void> {
  const { data, error } = await db
    .from('matches')
    .select('id, discord_match_channel_id, home:teams!matches_home_team_id_fkey(tag), away:teams!matches_away_team_id_fkey(tag)')
    .eq('id', matchId)
    .maybeSingle()
  if (error) throw error
  // deno-lint-ignore no-explicit-any
  const m = data as any
  if (!m?.discord_match_channel_id) return
  let s = await loadPoll(db, matchId)
  // Answers can arrive while a post is being edited: draw again until nothing changed meanwhile.
  for (let round = 0; s && round < 5; round++) {
    if (!s.open) {
      const ev = await findEvent(db, matchId, null, KIND)
      if (!ev?.discord_channel_id || !ev.discord_message_id) return
      await editMessage(ev.discord_channel_id, ev.discord_message_id, pollClosedMessage(m)).catch((err) => {
        if (!isGone(err)) throw err
      })
      // No message id = closed for good.
      const { error: e2 } = await db.from('bot_events').update({ discord_message_id: null }).eq('id', ev.id)
      if (e2) throw e2
      return
    }
    await putPost(db, matchId, null, KIND, m.discord_match_channel_id, pollMessage(m, s, siteUrl), edit)
    const now = await loadPoll(db, matchId)
    if (JSON.stringify(now) === JSON.stringify(s)) return
    s = now
    edit = true
  }
}

/**
 * Scheduler: posts new polls, closes settled ones and, once an hour, redraws the open ones (past
 * hours drop out, and a lost update is caught).
 */
export async function runPolls(db: SupabaseClient, siteUrl: string, now: number, onError: (matchId: string, err: unknown) => Promise<void>): Promise<number> {
  const [open, posted] = await Promise.all([
    db
      .from('matches')
      .select('id, schedule_by, seasons!inner(availability_poll_enabled)')
      .eq('seasons.availability_poll_enabled', true)
      .eq('stage', 'regular')
      .eq('status', 'scheduled')
      .eq('time_tbd', true)
      .not('discord_match_channel_id', 'is', null)
      .gte('play_by', new Date(now + 3600_000).toISOString()),
    db.from('bot_events').select('match_id').eq('kind', KIND).not('discord_message_id', 'is', null),
  ])
  if (open.error || posted.error) throw open.error ?? posted.error
  const hourly = new Date(now).getUTCMinutes() < 5
  // The same end as availability_open(): an hour before the teams have to agree.
  const isOpen = new Set((open.data ?? []).filter((m) => !m.schedule_by || Date.parse(m.schedule_by) >= now + 3600_000).map((m) => m.id as string))
  const hasPost = new Set((posted.data ?? []).map((e) => e.match_id as string))
  const due = [...new Set([...isOpen, ...hasPost])].filter((id) => hourly || isOpen.has(id) !== hasPost.has(id))
  for (const id of due) await syncPoll(db, id, siteUrl, hourly || !isOpen.has(id)).catch((err) => onError(id, err))
  return due.length
}
