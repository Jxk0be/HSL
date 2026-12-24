/**
 * Team-scheduled matches: Discord I/O shared by the scheduler (outbox events, reminders) and the
 * bot's /schedule command and buttons. Builders are in matchup_messages.ts; the weekly channel
 * itself is opened by matchday_flow.ts.
 *
 * Outbox events (queued by the match_*_time database functions and enforce_match_deadlines):
 *   match_time_proposal {event: 'proposed'|'answered', proposal_id, quiet?}
 *       proposed: post it with Accept/Decline (pinging the other team's captains)
 *       answered: redraw it; announce an accept, or a decline unless quiet (withdrawn/replaced/expired)
 *       answered + conflict: another match of one of the teams took the slot (clear_clashing_proposals):
 *           redraw it and tell both teams' captains to propose a new time
 *   match_unplayed {match_id}   deadline passed with no time: team channels + #admin-only
 *   match_staff_action {match_id, action, reason, ...}   Admin → Scheduling (set time, extend
 *       deadline, forfeit): the matchup channel and both team channels, once per outbox row
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { discordErrorCode, editMessage, sendMessage, UNKNOWN_CHANNEL, UNKNOWN_MESSAGE, type MessagePayload } from './discord.ts'
import { claimEvent, loadRosterDiscordIds, recordEvent, releaseEvent } from './match_data.ts'
import { withMentions } from './match_messages.ts'
import { withAdminPing } from './admin_alerts.ts'
import {
  deadlineReminder,
  dueAgreeReminder,
  dueDeadlineReminder,
  needsTimeAlert,
  parseStaffAction,
  staffActionNotice,
  timeConflictNotice,
  timeDeclinedNotice,
  timeProposalMessage,
  timeSetNotice,
  unplayedAdminNotice,
  unplayedTeamNotice,
  PROPOSAL_CUTOFF_HOURS,
  type MuMatch,
  type MuTeam,
  type UnplayedOutcome,
  type ProposalStatus,
  type TimeProposalView,
} from './matchup_messages.ts'

interface TeamRow extends MuTeam {
  channelId: string | null
  captainDiscordIds: string[]
  forfeitCount: number
}

const TEAM_COLS =
  'id, name, tag, discord_channel_id, forfeit_count, captain:profiles!teams_captain_id_fkey(discord_id), co:profiles!teams_co_captain_id_fkey(discord_id), co2:profiles!teams_co_captain_2_id_fkey(discord_id)'
const MATCH_COLS =
  `id, week, stage, status, best_of, play_by, schedule_by, scheduled_at, time_tbd, forfeit_team_id, double_forfeit, discord_match_channel_id, ` +
  `home:teams!matches_home_team_id_fkey(${TEAM_COLS}), away:teams!matches_away_team_id_fkey(${TEAM_COLS})`

// deno-lint-ignore no-explicit-any
function toTeam(t: any): TeamRow {
  return {
    id: t.id,
    name: t.name,
    tag: t.tag,
    channelId: t.discord_channel_id ?? null,
    forfeitCount: Number(t.forfeit_count ?? 0),
    captainDiscordIds: [t.captain?.discord_id, t.co?.discord_id, t.co2?.discord_id].filter((x): x is string => Boolean(x)),
  }
}

export interface MatchRow extends MuMatch {
  status: string
  scheduledAt: string
  timeTbd: boolean
  forfeitTeamId: string | null
  doubleForfeit: boolean
  channelId: string | null
  home: TeamRow
  away: TeamRow
}

// deno-lint-ignore no-explicit-any
function toMatch(m: any): MatchRow {
  return {
    id: m.id,
    week: m.week,
    stage: m.stage,
    status: m.status,
    playBy: m.play_by,
    scheduleBy: m.schedule_by,
    bestOf: m.best_of,
    scheduledAt: m.scheduled_at,
    timeTbd: m.time_tbd,
    forfeitTeamId: m.forfeit_team_id,
    doubleForfeit: m.double_forfeit,
    channelId: m.discord_match_channel_id ?? null,
    home: toTeam(m.home),
    away: toTeam(m.away),
  }
}

export async function loadMuMatch(db: SupabaseClient, matchId: string): Promise<MatchRow | null> {
  const { data } = await db.from('matches').select(MATCH_COLS).eq('id', matchId).maybeSingle()
  return data ? toMatch(data) : null
}

/** Edit a stored message; false when it no longer exists. */
async function editIfThere(channelId: string | null, messageId: string | null, payload: MessagePayload): Promise<boolean> {
  if (!channelId || !messageId || messageId === 'sending') return false
  try {
    await editMessage(channelId, messageId, payload)
    return true
  } catch (err) {
    const code = discordErrorCode(err)
    if (code === UNKNOWN_MESSAGE || code === UNKNOWN_CHANNEL) return false
    throw err
  }
}

// ---- Proposals -------------------------------------------------------------------------------

export async function loadTimeProposal(db: SupabaseClient, proposalId: string) {
  const { data } = await db
    .from('match_time_proposals')
    .select('id, match_id, team_id, proposed_at, status, closed_reason, conflict_match_id, discord_channel_id, discord_message_id, responder:profiles!match_time_proposals_responded_by_fkey(discord_username, activision_id)')
    .eq('id', proposalId)
    .maybeSingle()
  if (!data) return null
  const match = await loadMuMatch(db, data.match_id)
  if (!match) return null
  const proposer = data.team_id === match.home.id ? match.home : match.away
  const other = proposer.id === match.home.id ? match.away : match.home
  // deno-lint-ignore no-explicit-any
  const r = (data as any).responder
  let conflict: TimeProposalView['conflict'] = null
  if (data.closed_reason === 'time_conflict' && data.conflict_match_id) {
    const c = await loadMuMatch(db, data.conflict_match_id)
    if (c) conflict = { home: c.home, away: c.away, at: c.scheduledAt }
  }
  const view: TimeProposalView = {
    conflict,
    scheduleBy: match.scheduleBy,
    deadlinePassed: data.closed_reason === 'deadline',
    id: data.id,
    proposer,
    other,
    proposedAt: data.proposed_at,
    status: data.status as ProposalStatus,
    responder: r?.discord_username ?? r?.activision_id ?? null,
    currentAt: data.status === 'pending' && !match.timeTbd ? match.scheduledAt : null,
  }
  return { view, match, proposer, other, channelId: data.discord_channel_id as string | null, messageId: data.discord_message_id as string | null }
}

/** Posts a new proposal in the matchup channel (Accept/Decline, pinging the other team's captains). Once only. */
export async function postTimeProposal(db: SupabaseClient, proposalId: string, siteUrl: string) {
  const p = await loadTimeProposal(db, proposalId)
  if (!p || p.view.status !== 'pending' || p.messageId) return
  // No matchup channel yet (it opens each Monday): fall back to the other team's own channel.
  const channelId = p.match.channelId ?? p.other.channelId
  if (!channelId) throw new Error("Neither the matchup channel nor the team channel exists yet; retrying later")
  // Claim it first: the /schedule command and the scheduler may both try.
  const { data: claimed } = await db
    .from('match_time_proposals')
    .update({ discord_message_id: 'sending' })
    .eq('id', proposalId)
    .is('discord_message_id', null)
    .select('id')
  if (!claimed?.length) return
  try {
    const msg = await sendMessage(channelId, withMentions(timeProposalMessage(p.view, siteUrl, p.match.id), p.other.captainDiscordIds))
    await db.from('match_time_proposals').update({ discord_channel_id: channelId, discord_message_id: msg.id }).eq('id', proposalId)
  } catch (err) {
    await db.from('match_time_proposals').update({ discord_message_id: null }).eq('id', proposalId)
    throw err
  }
}

/** After an answer, withdrawal, replacement or expiry: redraws the post; announces accepts (and real declines). */
export async function finishTimeProposal(db: SupabaseClient, proposalId: string, siteUrl: string, quiet: boolean) {
  const p = await loadTimeProposal(db, proposalId)
  if (!p || p.view.status === 'pending') return
  await editIfThere(p.channelId, p.messageId, timeProposalMessage(p.view, siteUrl, p.match.id))
  const channel = p.match.channelId ?? p.channelId
  if (!channel || quiet) return
  if (p.view.status === 'expired' && p.view.conflict) {
    const notice = withMentions(timeConflictNotice({ ...p.view, conflict: p.view.conflict }, p.match.playBy, siteUrl, p.match.id), [
      ...p.proposer.captainDiscordIds,
      ...p.other.captainDiscordIds,
    ])
    if (p.match.channelId) {
      await sendMessage(p.match.channelId, notice)
    } else {
      // No matchup channel: tell each team in its own channel.
      for (const t of [p.proposer, p.other]) if (t.channelId) await sendMessage(t.channelId, notice)
    }
    return
  }
  if (p.view.status === 'declined') {
    await sendMessage(channel, withMentions(timeDeclinedNotice(p.view, p.match.playBy, p.match.timeTbd ? null : p.match.scheduledAt), p.proposer.captainDiscordIds))
    return
  }
  if (p.view.status !== 'accepted') return
  const { count } = await db
    .from('match_time_proposals')
    .select('id', { count: 'exact', head: true })
    .eq('match_id', p.match.id)
    .eq('status', 'accepted')
  // A playoff quarterfinal always had a time (the night's start), so its first agreed time is a move too.
  const moved = p.match.stage === 'playoff' || (count ?? 0) > 1
  const [home, away] = await Promise.all([loadRosterDiscordIds(db, p.match.home.id), loadRosterDiscordIds(db, p.match.away.id)])
  await sendMessage(
    channel,
    withMentions(timeSetNotice({ home: p.match.home, away: p.match.away, at: p.view.proposedAt, matchId: p.match.id, moved, scheduleBy: p.match.scheduleBy }, siteUrl), [
      ...home,
      ...away,
    ]),
  )
}

// ---- Deadline reminders (scheduler, every run) ------------------------------------------------

/** In the matchup channel, for matches with no agreed time: 48h and 24h before the last start, or the day before and the day the teams have to agree by. */
export async function runDeadlineReminders(
  db: SupabaseClient,
  siteUrl: string,
  now: number,
  onError: (matchId: string, err: unknown) => Promise<void>,
): Promise<number> {
  const { data, error } = await db
    .from('matches')
    .select(MATCH_COLS)
    .eq('time_tbd', true)
    .eq('status', 'scheduled')
    .not('discord_match_channel_id', 'is', null)
    .gt('play_by', new Date(now).toISOString())
    .or(`play_by.lte.${new Date(now + 48 * 3600_000).toISOString()},schedule_by.not.is.null`)
  if (error) throw error
  let posted = 0
  for (const m of (data ?? []).map(toMatch)) {
    const slot = m.scheduleBy ? dueAgreeReminder(m.scheduleBy, now) : dueDeadlineReminder(m.playBy, now)
    if (!slot || !m.channelId) continue
    try {
      const id = await claimEvent(db, m.id, null, `sched_remind:${slot}`)
      if (id === null) continue
      try {
        const msg = await sendMessage(m.channelId, withMentions(deadlineReminder(m, slot, siteUrl), [...m.home.captainDiscordIds, ...m.away.captainDiscordIds]))
        await recordEvent(db, id, m.channelId, msg.id)
        posted++
      } catch (err) {
        await releaseEvent(db, id)
        throw err
      }
    } catch (err) {
      await onError(m.id, err)
    }
  }
  return posted
}

/**
 * The teams ran out of time to agree: one post in #admin-only for all of them, pinging Staff. Each
 * match is claimed once (more time from Staff clears the claim, so a second miss is posted again).
 */
export async function runNeedsTimeAlert(db: SupabaseClient, siteUrl: string, now: number, adminChannel: string | null, staffRole: string | null): Promise<number> {
  if (!adminChannel) return 0
  const { data, error } = await db
    .from('matches')
    .select(MATCH_COLS)
    .eq('time_tbd', true)
    .eq('status', 'scheduled')
    .lte('schedule_by', new Date(now).toISOString())
    .order('play_by')
  if (error) throw error
  const claims: number[] = []
  const due: MatchRow[] = []
  try {
    for (const m of (data ?? []).map(toMatch)) {
      const id = await claimEvent(db, m.id, null, 'needs_time_admin')
      if (id === null) continue
      claims.push(id)
      due.push(m)
    }
    if (due.length) await sendMessage(adminChannel, withAdminPing(needsTimeAlert(due, siteUrl), staffRole))
  } catch (err) {
    for (const id of claims) await releaseEvent(db, id)
    throw err
  }
  return due.length
}

// ---- Deadline passed ------------------------------------------------------------------------

/** Tells both teams (and #admin-only) how an unplayed match was settled. */
export async function announceUnplayed(db: SupabaseClient, matchId: string, siteUrl: string, adminChannel: string | null, staffRole: string | null) {
  const m = await loadMuMatch(db, matchId)
  if (!m || m.status !== 'forfeit') return // an admin changed it since
  const [loser, winner] = m.forfeitTeamId === m.home.id ? [m.home, m.away] : [m.away, m.home]
  let outcome: UnplayedOutcome = { kind: 'single', loser, winner }
  if (m.doubleForfeit) outcome = { kind: 'double' }
  else if (m.stage === 'playoff') {
    // Single only if the winner proposed in time and the loser didn't; otherwise the seed decided it.
    const cutoff = new Date(new Date(m.playBy).getTime() - PROPOSAL_CUTOFF_HOURS * 3600_000).toISOString()
    const { data: tried } = await db.from('match_time_proposals').select('team_id').eq('match_id', m.id).lte('created_at', cutoff)
    const teams = new Set((tried ?? []).map((t) => t.team_id as string))
    if (!(teams.has(winner.id) && !teams.has(loser.id))) outcome = { kind: 'seed', loser, winner }
  }
  for (const team of [m.home, m.away]) {
    if (!team.channelId) continue
    const lost = outcome.kind === 'double' || outcome.loser.id === team.id
    const roster = lost ? await loadRosterDiscordIds(db, team.id) : team.captainDiscordIds
    await postClaimed(db, m.id, team.id, 'unplayed', team.channelId, withMentions(unplayedTeamNotice(m, outcome, team, team.forfeitCount, siteUrl), roster))
  }
  if (!adminChannel) return
  const counts = [m.home, m.away].map((t) => ({ team: t, count: t.forfeitCount }))
  const payload = unplayedAdminNotice(m, outcome, counts, siteUrl)
  // Ping admins only when a team reached the removal limit; otherwise it's just a record.
  await postClaimed(db, m.id, null, 'unplayed_admin', adminChannel, counts.some((c) => c.count >= 2) ? withAdminPing(payload, staffRole) : payload)
}

// ---- Staff decisions (Admin → Scheduling) ---------------------------------------------------

/**
 * Posts a staff action in the matchup channel (no pings) and both team channels. Team channels
 * ping the roster for a new time or a forfeit, and the captains for an extended deadline. Claimed
 * per outbox row (`staff:<id>`), so a retry never posts twice.
 */
export async function announceStaffAction(db: SupabaseClient, outboxId: number, payload: Record<string, unknown>, siteUrl: string) {
  const a = parseStaffAction(payload)
  if (!a) return
  const m = await loadMuMatch(db, String(payload.match_id ?? ''))
  if (!m) return
  const kind = `staff:${outboxId}`
  // Fixed-time matches have no deadline; the builders only print it for an extension.
  const mu = { ...m, playBy: m.playBy ?? m.scheduledAt }
  if (m.channelId) await postClaimed(db, m.id, null, kind, m.channelId, staffActionNotice(mu, a, null, siteUrl))
  for (const team of [m.home, m.away]) {
    if (!team.channelId) continue
    const ping = a.action === 'deadline_extended' ? team.captainDiscordIds : await loadRosterDiscordIds(db, team.id)
    const notice = staffActionNotice(mu, a, { team, forfeits: team.forfeitCount }, siteUrl)
    await postClaimed(db, m.id, team.id, kind, team.channelId, withMentions(notice, ping))
  }
}

/** Claim in bot_events, post, record; a refused post releases the claim so a retry can post it. */
export async function postClaimed(db: SupabaseClient, matchId: string, teamId: string | null, kind: string, channelId: string, payload: MessagePayload) {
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
