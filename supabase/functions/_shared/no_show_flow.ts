/**
 * No-show reports: Discord I/O. The database (report_no_show_as, admin_overturn_no_show) calls discord-sync
 * `no_show_changed` for an instant post and queues outbox `no_show {report_id, match_id, event}` as the
 * scheduler's retry; every post is claimed in bot_events, so it goes out once.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { deleteMessage, editMessage, type MessagePayload } from './discord.ts'
import { findEvent, loadRosterDiscordIds } from './match_data.ts'
import { withMentions } from './match_messages.ts'
import { loadMuMatch, postClaimed, type MatchRow } from './matchup_flow.ts'
import {
  noShowAlert,
  noShowNotice,
  noShowPrompt,
  noShowPromptDue,
  overturnedAlert,
  overturnedNotice,
  overturnedResult,
  PROMPT_FROM,
  REPORT_UNTIL,
} from './no_show_messages.ts'
import { isGone } from './veto_flow.ts'

async function editPosted(db: SupabaseClient, matchId: string, kind: string, payload: MessagePayload) {
  const ev = await findEvent(db, matchId, null, kind)
  if (!ev?.discord_channel_id || !ev.discord_message_id) return
  await editMessage(ev.discord_channel_id, ev.discord_message_id, payload).catch((err) => {
    if (!isGone(err)) throw err
  })
}

const teamsOf = (m: MatchRow, absentId: string) => (m.home.id === absentId ? { absent: m.home, reporter: m.away } : { absent: m.away, reporter: m.home })

/** Tells both teams and Staff about a report, or that it was overturned. */
export async function announceNoShow(db: SupabaseClient, reportId: string, event: string, siteUrl: string, adminChannel: string | null, staffRole: string | null): Promise<void> {
  const { data: r, error } = await db
    .from('no_show_reports')
    .select('id, match_id, absent_team_id, overturned_at, overturn_reason, by:profiles!no_show_reports_reported_by_fkey(discord_username, activision_id)')
    .eq('id', reportId)
    .maybeSingle()
  if (error) throw error
  const m = r ? await loadMuMatch(db, r.match_id) : null
  if (!r || !m) return
  const { absent, reporter } = teamsOf(m, r.absent_team_id)
  await closePrompts(db, m.id)

  if (event === 'overturned') {
    if (!r.overturned_at) return
    const reason = r.overturn_reason ?? 'no reason given'
    const kind = `noshow_over:${r.id}`
    const notice = overturnedNotice(m, absent, reason, siteUrl)
    if (m.channelId) await postClaimed(db, m.id, null, kind, m.channelId, notice)
    for (const t of [m.home, m.away]) {
      if (t.channelId) await postClaimed(db, m.id, t.id, kind, t.channelId, withMentions(notice, await loadRosterDiscordIds(db, t.id)))
    }
    await editPosted(db, m.id, `noshow_admin:${r.id}`, overturnedAlert(m, absent, reason, siteUrl))
    // Already settled again: that result redraws #results itself.
    if (!['confirmed', 'forfeit'].includes(m.status)) await editPosted(db, m.id, 'result', overturnedResult(m, siteUrl))
    return
  }

  // Taken back, or replaced by Staff, before this went out: nothing to announce.
  if (r.overturned_at || m.status !== 'forfeit' || m.forfeitTeamId !== absent.id) return
  // deno-lint-ignore no-explicit-any
  const by = (r as any).by
  const n = { reporter, absent, forfeits: absent.forfeitCount, by: by?.discord_username ?? by?.activision_id ?? null }
  const kind = `noshow:${r.id}`
  if (m.channelId) await postClaimed(db, m.id, null, kind, m.channelId, noShowNotice(m, n, null, siteUrl))
  for (const t of [m.home, m.away]) {
    if (!t.channelId) continue
    const ping = t.id === absent.id ? await loadRosterDiscordIds(db, t.id) : t.captainDiscordIds
    await postClaimed(db, m.id, t.id, kind, t.channelId, withMentions(noShowNotice(m, n, t.id, siteUrl), ping))
  }
  if (adminChannel) await postClaimed(db, m.id, null, `noshow_admin:${r.id}`, adminChannel, noShowAlert(m, n, siteUrl, staffRole))
}

/** Takes down "Is the other team missing?" posts; the claims stay, so none comes back. `keep` = still wanted. */
async function closePrompts(db: SupabaseClient, matchId: string | null, keep: ReadonlySet<string> = new Set()) {
  let q = db.from('bot_events').select('id, match_id, kind, discord_channel_id, discord_message_id').like('kind', 'nsp:%').not('discord_message_id', 'is', null)
  if (matchId) q = q.eq('match_id', matchId)
  const { data, error } = await q
  if (error) throw error
  for (const ev of data ?? []) {
    if (keep.has(`${ev.match_id}:${ev.kind}`)) continue
    await deleteMessage(ev.discord_channel_id, ev.discord_message_id).catch((err) => {
      if (!isGone(err)) throw err
    })
    await db.from('bot_events').update({ discord_message_id: null }).eq('id', ev.id)
  }
}

/** Scheduler: one quiet post per match that started 10 minutes ago with no score, gone after the hour. */
export async function runNoShowPrompts(db: SupabaseClient, siteUrl: string, now: number, onError: (matchId: string, err: unknown) => Promise<void>): Promise<number> {
  const { data, error } = await db
    .from('matches')
    .select('id, scheduled_at, discord_match_channel_id, maps:match_maps(id), stats:caster_map_stats(id)')
    .eq('stage', 'regular')
    .in('status', ['scheduled', 'checkin_open'])
    .eq('time_tbd', false)
    .not('schedule_by', 'is', null)
    .not('discord_match_channel_id', 'is', null)
    .is('discord_match_channel_closed_at', null)
    .gt('scheduled_at', new Date(now - REPORT_UNTIL).toISOString())
    .lte('scheduled_at', new Date(now - PROMPT_FROM).toISOString())
  if (error) throw error
  const started = (data ?? []).filter((m) => noShowPromptDue(m.scheduled_at, now) && !m.maps.length && !m.stats.length)
  const reported = new Set<string>()
  if (started.length) {
    const { data: reports, error: e2 } = await db.from('no_show_reports').select('match_id, match_time').in('match_id', started.map((m) => m.id))
    if (e2) throw e2
    for (const r of reports ?? []) reported.add(`${r.match_id}:${Date.parse(r.match_time)}`)
  }
  const due = started.filter((m) => !reported.has(`${m.id}:${Date.parse(m.scheduled_at)}`))
  const kindOf = (iso: string) => `nsp:${Math.floor(Date.parse(iso) / 1000)}`
  await closePrompts(db, null, new Set(due.map((m) => `${m.id}:${kindOf(m.scheduled_at)}`)))
  for (const row of due) {
    try {
      const m = await loadMuMatch(db, row.id)
      if (m) await postClaimed(db, m.id, null, kindOf(row.scheduled_at), row.discord_match_channel_id, noShowPrompt(m, siteUrl))
    } catch (err) {
      await onError(row.id, err)
    }
  }
  return due.length
}
