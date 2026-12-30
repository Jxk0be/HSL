/**
 * discord-scheduler: called by pg_cron every 5 minutes (header x-hal-sync-secret, the same Vault
 * secret as discord-sync). Deployed with verify_jwt off; the secret is the authentication.
 *
 * 1. Per-match posts in team channels: 24h and 1h reminders, the check-in button at T-15m, and a
 *    warning (plus #admin-only) if a team hasn't checked in at the start time.
 * 2. Drains notifications_outbox for the types it handles: results to #results, "Now live" to
 *    #announcements, reschedule notices to both team channels, check-in confirmations, and new
 *    disputes to #admin-only, #teams-recruiting cards and "I'm interested" notices, and preseason invites, shared channels and proposals
 *    (preseason_flow.ts). Other types stay queued for later features.
 *
 * 2b. Match-day channels for both teams (matchday_flow.ts): weekly matchup channels for
 *     team-scheduled matches from Monday 12:00 AM ET, 15 minutes before for fixed-time ones; plus
 *     48h/24h deadline reminders for matches with no agreed time (matchup_flow.ts).
 *
 * 3. Live boards (board_sync.ts): #team-rosters, #standings, #match-schedule, #sub-board and the
 *    weekly #player-of-the-week post, edited only when their content changes.
 *
 * Every post is claimed in bot_events first, so overlapping runs never double-post.
 */
import { finishApplication, postApplication, runApplicationNudges } from '../_shared/application_flow.ts'
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { adminClient } from '../_shared/supabase.ts'
import { describeDiscordError, editMessage, sendMessage, type MessagePayload } from '../_shared/discord.ts'
import {
  claimEvent,
  findEvent,
  loadStaffRoleId,
  loadChannels,
  loadMatch,
  MATCH_COLUMNS,
  recordEvent,
  releaseEvent,
  toBotMatch,
  type BotMatch,
  type BotTeam,
  type ChannelSettings,
} from '../_shared/match_data.ts'
import {
  adminMissingCheckinMessage,
  checkedInMessage,
  checkinOpenMessage,
  liveMessage,
  missingCheckinMessage,
  reminderMessage,
  resultMessage,
  topPerformer,
} from '../_shared/match_messages.ts'
import { dueKinds, scanWindow, type Kind } from './plan.ts'
import { deleteLfgMessage, publishLfg } from '../_shared/lfg_sync.ts'
import { deleteFlyer, deleteRecruitMessage, notifyInterest, publishRecruit } from '../_shared/recruit_sync.ts'
import { syncMatchdayChannels, syncPlayoffGeneral } from '../_shared/matchday_flow.ts'
import { announceStaffAction, announceUnplayed, finishTimeProposal, postTimeProposal, runDeadlineReminders, runNeedsTimeAlert } from '../_shared/matchup_flow.ts'
import { refreshDiscordProfiles } from '../_shared/discord_profile.ts'
import { finishRescheduleRequest, postRescheduleRequest } from '../_shared/reschedule_flow.ts'
import { closeDisputeThread, ensureDisputeThread, postDisputeComment, reopenDisputeThread } from '../_shared/dispute_flow.ts'
import { handleEsubEvent } from '../_shared/esub_flow.ts'
import { runAutoAnnouncements } from '../_shared/announcement_flow.ts'
import { runDiscordWarnings } from '../_shared/discord_warning_flow.ts'
import { handleInviteEvent } from '../_shared/invite_flow.ts'
import { syncBoards } from '../_shared/board_sync.ts'
import { announceCancelledPairing, finishProposal, postProposal, removeChannel, setupPairing, syncInvite } from '../_shared/preseason_flow.ts'
import { membersSyncDue, syncServerMembers } from '../_shared/members_sync.ts'
import { handleClaimEvent } from '../_shared/claim_flow.ts'
import { runAuditFeed } from '../_shared/audit_feed.ts'
import { runTransactionsFeed } from '../_shared/transactions_feed.ts'
import { runIntegrityFeed } from '../_shared/integrity_feed.ts'
import { runAwardPosts } from '../_shared/award_flow.ts'
import { runPickemPosts } from '../_shared/pickem_flow.ts'
import { runRecapPost } from '../_shared/recap_flow.ts'
import { runRuleUpdates } from '../_shared/rule_updates.ts'
import { runRulesSummary } from '../_shared/rules_summary.ts'
import { runNoticeDms } from '../_shared/notice_dm_flow.ts'
import { discordIdsOf, loadCheckin, runCheckins, syncCheckin, syncUnchecked } from '../_shared/checkin_flow.ts'
import { adminShortAtStart, checkedIn, checkinReminder, isReady, shortAtStart } from '../_shared/checkin_messages.ts'
import { announceNoShow, runNoShowPrompts } from '../_shared/no_show_flow.ts'
import { runPolls } from '../_shared/availability_flow.ts'
import { runVetoPosts } from '../_shared/veto_flow.ts'
import { runCasterClaims } from '../_shared/caster_flow.ts'
import { runScrims } from '../_shared/scrim_flow.ts'
import { runEightsRole } from '../_shared/eights_role.ts'
import { runUnlockPosts } from '../_shared/unlock_flow.ts'
import { disputeAlert, mismatchAlert, rankExceptionAlert, teamPendingAlert, unreportedAlert, withAdminPing } from '../_shared/admin_alerts.ts'

const HANDLED = [
  'match_result',
  'broadcast_live',
  'reschedule_requested',
  'reschedule_accepted',
  'reschedule_declined',
  'reschedule_cancelled',
  'reschedule_expired',
  'checked_in',
  'dispute_opened',
  'dispute_comment',
  'dispute_resolved',
  'dispute_reopened',
  'lfg_changed',
  'lfg_deleted',
  'recruit_changed',
  'recruit_deleted',
  'recruit_interest',
  'emergency_sub_requested',
  'emergency_sub_accepted',
  'emergency_sub_declined',
  'emergency_sub_reviewed',
  'team_pending',
  'team_application_submitted',
  'team_application_reviewed',
  'rank_exception_needed',
  'mismatch_opened',
  'team_invite_sent',
  'team_invite_closed',
  'preseason_invite',
  'preseason_pairing',
  'preseason_proposal',
  'preseason_pairing_cancelled',
  'preseason_channel_removed',
  'match_time_proposal',
  'match_unplayed',
  'match_staff_action',
  'imported_claim_opened',
  'imported_claim_reviewed',
  'sheet_unchecked',
  'no_show',
]
const MAX_ATTEMPTS = 5

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } })

interface Ctx {
  db: SupabaseClient
  siteUrl: string
  channels: ChannelSettings
  /** HSL Staff role id: every admin alert pings it. */
  staffRole: string | null
  stats: Record<string, number>
}

const bump = (ctx: Ctx, key: string) => (ctx.stats[key] = (ctx.stats[key] ?? 0) + 1)

/** Claim, post, record. Releases the claim if Discord refuses, so the next run retries. */
async function postOnce(ctx: Ctx, matchId: string, teamId: string | null, kind: string, channelId: string, payload: MessagePayload) {
  const id = await claimEvent(ctx.db, matchId, teamId, kind)
  if (id === null) return
  try {
    const msg = await sendMessage(channelId, payload)
    await recordEvent(ctx.db, id, channelId, msg.id)
    bump(ctx, kind)
  } catch (err) {
    await releaseEvent(ctx.db, id)
    throw err
  }
}

async function logError(ctx: Ctx, action: string, payload: unknown, err: unknown) {
  const message = describeDiscordError(err)
  console.error(action, message)
  bump(ctx, 'errors')
  await ctx.db.from('discord_sync_errors').insert({ action: `scheduler:${action}`, payload, error: message.slice(0, 2000) })
}

// ---- 1. Per-match posts ------------------------------------------------------------------
function messageFor(kind: Kind, m: BotMatch, team: BotTeam, siteUrl: string): MessagePayload {
  switch (kind) {
    case 'reminder_24h':
      return reminderMessage(m, team.id, 24, siteUrl)
    case 'reminder_1h':
      return reminderMessage(m, team.id, 1, siteUrl)
    case 'checkin':
      return checkinOpenMessage(m, team.id, siteUrl)
    case 'checkin_missing':
      return missingCheckinMessage(m, team.id, team.captainDiscordIds, siteUrl)
  }
}

async function matchPosts(ctx: Ctx, now: number) {
  const { from, to } = scanWindow(now)
  const { data, error } = await ctx.db
    .from('matches')
    .select(MATCH_COLUMNS)
    .in('status', ['scheduled', 'checkin_open'])
    .eq('time_tbd', false) // no agreed time yet: scheduled_at is only the deadline
    .gte('scheduled_at', from)
    .lt('scheduled_at', to)
  if (error) throw error
  const matches = (data ?? []).map(toBotMatch)
  if (!matches.length) return
  const { data: checkins } = await ctx.db.from('checkins').select('match_id, team_id').in('match_id', matches.map((m) => m.id))
  const checked = new Set((checkins ?? []).map((c) => `${c.match_id}:${c.team_id}`))

  for (const m of matches) {
    if (m.scheduleBy) {
      await playerCheckinPosts(ctx, m, now).catch((err) => logError(ctx, 'player_checkin', { match_id: m.id }, err))
      continue
    }
    const missing: BotTeam[] = []
    for (const team of [m.home, m.away]) {
      const kinds = dueKinds(m.scheduledAt, now, checked.has(`${m.id}:${team.id}`), { playoff: m.stage === 'playoff' })
      if (kinds.includes('checkin_missing')) missing.push(team)
      if (!team.channelId) continue
      for (const kind of kinds) {
        try {
          await postOnce(ctx, m.id, team.id, kind, team.channelId, messageFor(kind, m, team, ctx.siteUrl))
        } catch (err) {
          await logError(ctx, kind, { match_id: m.id, team_id: team.id }, err)
        }
      }
    }
    if (missing.length && ctx.channels.admin) {
      try {
        await postOnce(ctx, m.id, null, 'checkin_missing_admin', ctx.channels.admin, withAdminPing(adminMissingCheckinMessage(m, missing, ctx.siteUrl), ctx.staffRole))
      } catch (err) {
        await logError(ctx, 'checkin_missing_admin', { match_id: m.id }, err)
      }
    }
  }
}

/** Every player checks in for themselves: the reminders say who's missing, and a team short at the start needs Staff. */
async function playerCheckinPosts(ctx: Ctx, m: BotMatch, now: number) {
  const s = await loadCheckin(ctx.db, m.id)
  if (!s) return
  const ids = await discordIdsOf(ctx.db, s.people.map((p) => p.id))
  // The players were asked when the time was set: no 24h reminder right on top of that.
  const { data: asked } = await ctx.db.from('bot_events').select('sent_at').eq('match_id', m.id).eq('kind', `ci:${s.key}`).maybeSingle()
  const justAsked = Boolean(asked && now - Date.parse(asked.sent_at) < 2 * 3600_000)
  const short: { team: BotTeam; count: number }[] = []
  for (const team of [m.home, m.away]) {
    const count = checkedIn(s, team.id).length
    for (const kind of dueKinds(m.scheduledAt, now, isReady(s, team.id))) {
      if (kind === 'checkin' || (kind === 'reminder_24h' && justAsked)) continue
      if (kind === 'checkin_missing') short.push({ team, count })
      if (!team.channelId) continue
      const payload = kind === 'checkin_missing'
        ? shortAtStart(m, team.id, count, team.captainDiscordIds, ctx.siteUrl)
        : checkinReminder(m, team.id, s, ids, kind === 'reminder_24h' ? 24 : 1, ctx.siteUrl, now)
      try {
        await postOnce(ctx, m.id, team.id, kind, team.channelId, payload)
      } catch (err) {
        await logError(ctx, kind, { match_id: m.id, team_id: team.id }, err)
      }
    }
  }
  if (short.length && ctx.channels.admin) {
    await postOnce(ctx, m.id, null, 'checkin_missing_admin', ctx.channels.admin, adminShortAtStart(m, short, ctx.siteUrl, ctx.staffRole))
  }
}

/** Matches that started over 24h ago (up to a week) with no result: an admin has to act. */
async function unreportedAlerts(ctx: Ctx, now: number) {
  if (!ctx.channels.admin) return
  const { data, error } = await ctx.db
    .from('matches')
    .select(MATCH_COLUMNS)
    .in('status', ['scheduled', 'checkin_open', 'live', 'awaiting_reports'])
    .eq('time_tbd', false)
    .lt('scheduled_at', new Date(now - 24 * 3600_000).toISOString())
    .gte('scheduled_at', new Date(now - 7 * 24 * 3600_000).toISOString())
  if (error) throw error
  for (const m of (data ?? []).map(toBotMatch)) {
    try {
      await postOnce(ctx, m.id, null, 'unreported_admin', ctx.channels.admin, withAdminPing(unreportedAlert(m, ctx.siteUrl), ctx.staffRole))
    } catch (err) {
      await logError(ctx, 'unreported_admin', { match_id: m.id }, err)
    }
  }
}

// ---- 2. Outbox --------------------------------------------------------------------------
async function postResult(ctx: Ctx, matchId: string) {
  if (!ctx.channels.results) throw new Error('No #results channel set (Admin → Discord)')
  const m = await loadMatch(ctx.db, matchId)
  if (!m || (m.status !== 'confirmed' && m.status !== 'forfeit')) return // changed since; nothing to post
  // Named only in a season with 2+ divisions. A failed read just leaves it out.
  const { data: placed } = await ctx.db.from('matches').select('division:divisions(name), season:seasons(divisions(id))').eq('id', matchId).maybeSingle()
  // deno-lint-ignore no-explicit-any
  const { division, season } = (placed ?? {}) as any
  const { data: maps } = await ctx.db
    .from('match_maps')
    .select('id, map_number, home_score, away_score, mode:game_modes(name), map:maps(name)')
    .eq('match_id', matchId)
    .order('map_number')
  // deno-lint-ignore no-explicit-any
  const rows = (maps ?? []) as any[]
  const tagOf = (teamId: string) => (teamId === m.home.id ? m.home.tag : m.away.tag)
  // Player stats come from casters (caster_map_stats), public once the result is confirmed.
  const { data: stats } = m.status === 'confirmed' ? await ctx.db.rpc('match_caster_stats', { p_match_id: matchId }) : { data: [] }
  const top = topPerformer(
    // deno-lint-ignore no-explicit-any
    ((stats ?? []) as any[]).map((s) => ({
      userId: s.player_key,
      name: s.player_name,
      team: tagOf(s.team_id),
      kills: s.kills,
      deaths: s.deaths,
      mapId: String(s.map_number),
    })),
  )
  const payload = resultMessage(
    { ...m, status: m.status, division: season?.divisions?.length > 1 ? division?.name : null },
    rows.map((x) => ({ number: x.map_number, mode: x.mode?.name ?? 'Mode', map: x.map?.name ?? 'Map', homeScore: x.home_score, awayScore: x.away_score })),
    top,
    ctx.siteUrl,
  )
  // A changed result edits the original post instead of posting twice.
  const existing = await findEvent(ctx.db, matchId, null, 'result')
  if (existing?.discord_channel_id && existing.discord_message_id) {
    await editMessage(existing.discord_channel_id, existing.discord_message_id, payload)
    bump(ctx, 'result_edited')
    return
  }
  await postOnce(ctx, matchId, null, 'result', ctx.channels.results, payload)
}

async function handleOutbox(ctx: Ctx, row: { id: number; type: string; payload: Record<string, unknown> }) {
  const p = row.payload
  const matchId = String(p.match_id ?? '')
  switch (row.type) {
    case 'match_result':
      return postResult(ctx, matchId)
    case 'broadcast_live': {
      if (!ctx.channels.announcements) throw new Error('No #announcements channel set (Admin → Discord)')
      const m = await loadMatch(ctx.db, matchId)
      if (!m) return
      const { data: caster } = await ctx.db.from('profiles').select('discord_username, activision_id').eq('id', String(p.caster_id)).maybeSingle()
      const msg = await sendMessage(ctx.channels.announcements, liveMessage(m, String(p.url), caster?.discord_username ?? caster?.activision_id ?? 'a league caster', ctx.siteUrl))
      bump(ctx, 'live')
      return msg
    }
    case 'reschedule_requested':
      await postRescheduleRequest(ctx.db, String(p.request_id), ctx.siteUrl)
      bump(ctx, 'reschedule')
      return
    case 'reschedule_accepted':
    case 'reschedule_declined':
    case 'reschedule_cancelled':
    case 'reschedule_expired':
      await finishRescheduleRequest(ctx.db, String(p.request_id), ctx.siteUrl)
      bump(ctx, 'reschedule')
      return
    case 'checked_in': {
      // Turn the team's check-in post into "Checked in: …" (site check-ins; the button does it itself too).
      const ev = await findEvent(ctx.db, matchId, String(p.team_id), 'checkin')
      if (!ev?.discord_channel_id || !ev.discord_message_id) return
      const m = await loadMatch(ctx.db, matchId)
      const { data: ci } = await ctx.db.from('checkins').select('player_ids, checked_in_at').eq('match_id', matchId).eq('team_id', String(p.team_id)).maybeSingle()
      if (!m || !ci) return
      const { data: people } = await ctx.db.from('profiles').select('id, discord_username, activision_id').in('id', ci.player_ids)
      const names = (ci.player_ids as string[]).map((id) => {
        const x = (people ?? []).find((q) => q.id === id)
        return x?.discord_username ?? x?.activision_id ?? 'Player'
      })
      await editMessage(ev.discord_channel_id, ev.discord_message_id, checkedInMessage(m, String(p.team_id), names, ci.checked_in_at, ctx.siteUrl))
      return
    }
    case 'lfg_changed': {
      // Edited on the site: edit the post. Deactivated or joined a team: delete it.
      const where = await publishLfg(ctx.db, String(p.post_id), ctx.channels.lfg, ctx.siteUrl)
      if (!where) await deleteLfgMessage(p.channel_id as string | null, p.message_id as string | null)
      bump(ctx, 'lfg')
      return
    }
    case 'dispute_comment':
      await postDisputeComment(ctx.db, String(p.dispute_id), String(p.comment_id))
      return
    case 'dispute_resolved':
      await closeDisputeThread(ctx.db, String(p.dispute_id), ctx.siteUrl)
      return
    case 'dispute_reopened':
      await reopenDisputeThread(ctx.db, String(p.dispute_id))
      return
    case 'emergency_sub_requested':
    case 'emergency_sub_accepted':
    case 'emergency_sub_declined':
    case 'emergency_sub_reviewed':
      await handleEsubEvent(ctx.db, row.type, String(p.request_id), ctx.siteUrl)
      bump(ctx, 'esub')
      if (row.type === 'emergency_sub_reviewed') {
        // An approved emergency sub counts as checked in. The hourly redraw catches a failure.
        const { data: r } = await ctx.db.from('roster_requests').select('match_id').eq('id', String(p.request_id)).maybeSingle()
        if (r?.match_id) await syncCheckin(ctx.db, r.match_id, ctx.siteUrl).catch((err) => logError(ctx, 'checkin', { match_id: r.match_id }, err))
      }
      return
    case 'recruit_changed':
      // Team recruiting post saved, removed or closed (roster full, team removed, rosters locked).
      await publishRecruit(ctx.db, String(p.post_id), ctx.channels.recruiting, ctx.siteUrl)
      bump(ctx, 'recruit')
      return
    case 'recruit_deleted':
      await deleteRecruitMessage(p.channel_id as string | null, p.message_id as string | null)
      await deleteFlyer(ctx.db, (p.flyer_path as string | undefined) ?? null)
      bump(ctx, 'recruit')
      return
    case 'recruit_interest':
      await notifyInterest(ctx.db, String(p.post_id), String(p.user_id), ctx.siteUrl)
      bump(ctx, 'recruit_interest')
      return
    case 'lfg_deleted':
      await deleteLfgMessage(p.channel_id as string | null, p.message_id as string | null)
      bump(ctx, 'lfg')
      return
    case 'dispute_opened': {
      // Private thread in #disputes (once; /dispute may already have made it), plus a ping in #admin-only.
      const threadId = ctx.channels.disputes
        ? await ensureDisputeThread(ctx.db, String(p.dispute_id), ctx.channels.disputes, ctx.siteUrl)
        : null
      bump(ctx, 'dispute')
      if (!ctx.channels.admin) return
      const m = await loadMatch(ctx.db, matchId)
      if (!m) return
      await postOnce(ctx, m.id, null, `dispute_admin:${String(p.dispute_id)}`, ctx.channels.admin,
        withAdminPing(disputeAlert(m, String(p.category), ctx.siteUrl, threadId), ctx.staffRole))
      return
    }
    case 'team_invite_sent':
    case 'team_invite_closed':
      await handleInviteEvent(ctx.db, row.type, String(p.invite_id), ctx.siteUrl)
      bump(ctx, 'invite')
      return
    case 'team_pending': {
      if (!ctx.channels.admin) return
      const { data: t } = await ctx.db
        .from('teams')
        .select('name, tag, status, captain:profiles!teams_captain_id_fkey(discord_username, activision_id), members:team_members(left_at, is_emergency, role)')
        .eq('id', String(p.team_id))
        .maybeSingle()
      if (!t || t.status !== 'pending') return // approved or removed since
      // deno-lint-ignore no-explicit-any
      const players = ((t as any).members ?? []).filter((x: { left_at: string | null; is_emergency: boolean; role: string }) => !x.left_at && !x.is_emergency && x.role !== 'manager').length
      if (players < 4) return // dropped below 4 before the alert went out
      // deno-lint-ignore no-explicit-any
      const cap = (t as any).captain
      await sendMessage(ctx.channels.admin, withAdminPing(
        teamPendingAlert({ name: t.name, tag: t.tag, captain: cap?.discord_username ?? cap?.activision_id ?? 'a player', players }, ctx.siteUrl),
        ctx.staffRole,
      ))
      bump(ctx, 'admin_alert')
      return
    }
    case 'team_application_submitted':
      if (await postApplication(ctx.db, String(p.team_id), ctx.channels, ctx.staffRole, ctx.siteUrl)) bump(ctx, 'application')
      return
    case 'team_application_reviewed':
      if (await finishApplication(ctx.db, String(p.team_id), ctx.siteUrl)) bump(ctx, 'application')
      return
    case 'rank_exception_needed': {
      if (!ctx.channels.admin) return
      const { data: pr } = await ctx.db
        .from('profiles')
        .select('id, activision_id, discord_username, cod_rank, rank_exception_at')
        .eq('id', String(p.user_id))
        .maybeSingle()
      if (!pr || pr.cod_rank !== 'iridescent' || pr.rank_exception_at) return // changed or approved since
      await sendMessage(ctx.channels.admin, withAdminPing(
        rankExceptionAlert({ id: pr.id, name: pr.activision_id ?? pr.discord_username ?? 'A player' }, ctx.siteUrl),
        ctx.staffRole,
      ))
      bump(ctx, 'admin_alert')
      return
    }
    case 'preseason_invite':
      await syncInvite(ctx.db, String(p.team_id), ctx.siteUrl)
      bump(ctx, 'preseason')
      return
    case 'preseason_pairing':
      await setupPairing(ctx.db, String(p.pairing_id), ctx.siteUrl)
      bump(ctx, 'preseason')
      return
    case 'preseason_proposal':
      if (p.event === 'answered') await finishProposal(ctx.db, String(p.proposal_id), ctx.siteUrl)
      else await postProposal(ctx.db, String(p.proposal_id), ctx.siteUrl)
      bump(ctx, 'preseason')
      return
    case 'preseason_pairing_cancelled':
      await announceCancelledPairing(ctx.db, String(p.pairing_id))
      return
    case 'preseason_channel_removed':
      await removeChannel(String(p.channel_id))
      return
    case 'match_time_proposal':
      if (p.event === 'answered') await finishTimeProposal(ctx.db, String(p.proposal_id), ctx.siteUrl, p.quiet === true)
      else await postTimeProposal(ctx.db, String(p.proposal_id), ctx.siteUrl)
      bump(ctx, 'match_time')
      return
    case 'match_unplayed':
      await announceUnplayed(ctx.db, matchId, ctx.siteUrl, ctx.channels.admin, ctx.staffRole)
      bump(ctx, 'unplayed')
      return
    case 'match_staff_action':
      await announceStaffAction(ctx.db, row.id, p, ctx.siteUrl)
      bump(ctx, 'staff_action')
      return
    case 'no_show':
      await announceNoShow(ctx.db, String(p.report_id), String(p.event), ctx.siteUrl, ctx.channels.admin, ctx.staffRole)
      bump(ctx, 'no_show')
      return
    case 'sheet_unchecked':
      await syncUnchecked(ctx.db, matchId, ctx.siteUrl, ctx.channels.admin, ctx.staffRole)
      return
    case 'imported_claim_opened':
    case 'imported_claim_reviewed':
      await handleClaimEvent(ctx.db, row.type, String(p.claim_id), { siteUrl: ctx.siteUrl, adminChannel: ctx.channels.admin, staffRole: ctx.staffRole })
      bump(ctx, 'imported_claim')
      return
    case 'mismatch_opened': {
      if (!ctx.channels.admin) return
      const m = await loadMatch(ctx.db, matchId)
      if (!m) return
      // One alert per match (reports can add mismatches in several batches).
      await postOnce(ctx, m.id, null, 'mismatch_admin', ctx.channels.admin,
        withAdminPing(mismatchAlert(m, Number(p.fields ?? 1), ctx.siteUrl), ctx.staffRole))
      return
    }
  }
}

async function drainOutbox(ctx: Ctx) {
  const { data, error } = await ctx.db
    .from('notifications_outbox')
    .select('id, type, payload, attempts')
    .is('sent_at', null)
    .in('type', HANDLED)
    .order('id')
    .limit(40)
  if (error) throw error
  for (const row of data ?? []) {
    try {
      await handleOutbox(ctx, row as { id: number; type: string; payload: Record<string, unknown> })
      await ctx.db.from('notifications_outbox').update({ sent_at: new Date().toISOString(), attempts: row.attempts + 1 }).eq('id', row.id)
    } catch (err) {
      const attempts = row.attempts + 1
      const message = err instanceof Error ? err.message : String(err)
      await ctx.db
        .from('notifications_outbox')
        .update({ attempts, last_error: message.slice(0, 500), sent_at: attempts >= MAX_ATTEMPTS ? new Date().toISOString() : null })
        .eq('id', row.id)
      await logError(ctx, row.type, { outbox_id: row.id }, err)
    }
  }
}

// ---- Entry -------------------------------------------------------------------------------
let cachedSecret: { value: string | null; at: number } | null = null
async function syncSecret(db: SupabaseClient): Promise<string | null> {
  if (cachedSecret && Date.now() - cachedSecret.at < 5 * 60_000) return cachedSecret.value
  const { data } = await db.rpc('discord_sync_secret')
  cachedSecret = { value: typeof data === 'string' ? data : null, at: Date.now() }
  return cachedSecret.value
}

function safeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false
  let diff = 0
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i)
  return diff === 0
}

/** Ask discord-sync to carry on any unfinished season cleanup (it claims the season itself). */
async function nudgeSeasonCleanups(db: SupabaseClient): Promise<number> {
  const { data: due } = await db.rpc('season_cleanup_due')
  const ids = (due ?? []) as string[]
  if (!ids.length) return 0
  const url = Deno.env.get('SUPABASE_URL')
  const { data: secret } = await db.rpc('discord_sync_secret')
  if (!url || typeof secret !== 'string') return 0
  for (const seasonId of ids) {
    await fetch(`${url}/functions/v1/discord-sync`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'x-hal-sync-secret': secret },
      body: JSON.stringify({ action: 'season_cleanup', season_id: seasonId }),
    })
  }
  return ids.length
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405)
  const db = adminClient()
  const given = req.headers.get('x-hal-sync-secret')
  const expected = await syncSecret(db)
  if (!given || !expected || !safeEqual(given, expected)) return json({ error: 'unauthorized' }, 401)

  const ctx: Ctx = {
    db,
    siteUrl: (Deno.env.get('SITE_URL') ?? 'http://localhost:5174').replace(/\/+$/, ''),
    channels: await loadChannels(db),
    staffRole: await loadStaffRoleId(db),
    stats: {},
  }
  try {
    await matchPosts(ctx, Date.now())
  } catch (err) {
    await logError(ctx, 'match_posts', {}, err)
  }
  try {
    // Shared match-day channels: open 15 minutes before, archive once settled (matchday_flow.ts).
    const md = await syncMatchdayChannels(ctx.db, ctx.siteUrl, Date.now(), (what, matchId, err) => logError(ctx, what, { match_id: matchId }, err))
    if (md.opened) ctx.stats.matchday_opened = md.opened
    if (md.archived) ctx.stats.matchday_archived = md.archived
    if (md.repaired) ctx.stats.matchday_repaired = md.repaired
  } catch (err) {
    await logError(ctx, 'matchday', {}, err)
  }
  try {
    // #playoff-general for each bracket's teams, once it exists (matchday_flow.ts).
    const pg = await syncPlayoffGeneral(ctx.db, ctx.siteUrl)
    if (pg.opened) ctx.stats.playoff_general_opened = pg.opened
    if (pg.updated) ctx.stats.playoff_general_updated = pg.updated
  } catch (err) {
    await logError(ctx, 'playoff_general', {}, err)
  }
  try {
    // Team-scheduled matches with no agreed time: reminders before the deadline.
    const n = await runDeadlineReminders(ctx.db, ctx.siteUrl, Date.now(), (matchId, err) => logError(ctx, 'deadline_reminder', { match_id: matchId }, err))
    if (n) ctx.stats.deadline_reminders = n
  } catch (err) {
    await logError(ctx, 'deadline_reminder', {}, err)
  }
  try {
    // The teams ran out of time to agree: Staff set these.
    const n = await runNeedsTimeAlert(ctx.db, ctx.siteUrl, Date.now(), ctx.channels.admin, ctx.staffRole)
    if (n) ctx.stats.needs_time_alert = n
  } catch (err) {
    await logError(ctx, 'needs_time_admin', {}, err)
  }
  try {
    const n = await runAutoAnnouncements(ctx.db, ctx.siteUrl)
    if (n) ctx.stats.announcements = n
  } catch (err) {
    await logError(ctx, 'announcements', {}, err)
  }
  try {
    // Rule 3.13: warn teams whose players aren't in the Discord (discord_warning.ts has the schedule).
    const n = await runDiscordWarnings(ctx.db, ctx.siteUrl, new Date(), (teamId, err) => logError(ctx, 'discord_warning', { team_id: teamId }, err))
    if (n) ctx.stats.discord_warnings = n
  } catch (err) {
    await logError(ctx, 'discord_warning', {}, err)
  }
  try {
    // Server members cache for caster stats (members_sync.ts), at most once an hour.
    const guildId = Deno.env.get('DISCORD_GUILD_ID')
    const { data: last } = await ctx.db.rpc('server_members_synced_at')
    if (guildId && membersSyncDue((last as string | null) ?? null, Date.now())) {
      ctx.stats.server_members = await syncServerMembers(ctx.db, guildId)
    }
  } catch (err) {
    await logError(ctx, 'server_members', {}, err)
  }
  try {
    await unreportedAlerts(ctx, Date.now())
  } catch (err) {
    await logError(ctx, 'unreported_admin', {}, err)
  }
  try {
    // An ended season's Discord cleanup that stopped part way (discord-sync season_cleanup).
    const n = await nudgeSeasonCleanups(ctx.db)
    if (n) ctx.stats.season_cleanup = n
  } catch (err) {
    await logError(ctx, 'season_cleanup', {}, err)
  }
  try {
    // Recruiting posts whose season locked rosters or ended: queue their removal before draining.
    await ctx.db.rpc('recruit_close_stale')
  } catch (err) {
    await logError(ctx, 'recruit_close_stale', {}, err)
  }
  try {
    await drainOutbox(ctx)
  } catch (err) {
    await logError(ctx, 'outbox', {}, err)
  }
  try {
    // #achievements: one post per player for what they unlocked since the last pass (unlock_flow.ts).
    const n = await runUnlockPosts(ctx.db, ctx.channels.achievements, ctx.siteUrl, (userId, err) => logError(ctx, 'player_unlocks', { user_id: userId }, err))
    if (n) ctx.stats.unlocks = n
  } catch (err) {
    await logError(ctx, 'player_unlocks', {}, err)
  }
  try {
    // Site notifications as DMs: replies, mentions, playoff news, one bundled DM per person (notice_dm_flow.ts).
    const n = await runNoticeDms(ctx.db, ctx.siteUrl, (userId, err) => logError(ctx, 'notice_dm', { user_id: userId }, err))
    if (n) ctx.stats.notice_dms = n
  } catch (err) {
    await logError(ctx, 'notice_dm', {}, err)
  }
  try {
    // Pick'em: open, last call, results (pickem_messages.ts decides what's due).
    const n = await runPickemPosts(ctx.db, ctx.channels.pickem ?? ctx.channels.announcements, ctx.siteUrl)
    if (n) ctx.stats.pickem = n
  } catch (err) {
    await logError(ctx, 'pickem', {}, err)
  }
  try {
    // Availability polls: post them in new matchup channels, close them once a time is agreed.
    const n = await runPolls(ctx.db, ctx.siteUrl, Date.now(), (matchId, err) => logError(ctx, 'availability', { match_id: matchId }, err))
    if (n) ctx.stats.polls = n
  } catch (err) {
    await logError(ctx, 'availability', {}, err)
  }
  try {
    // Player check-in posts: new channels, matches that started, and a redraw once an hour.
    const n = await runCheckins(ctx.db, ctx.siteUrl, Date.now(), (matchId, err) => logError(ctx, 'checkin', { match_id: matchId }, err))
    if (n) ctx.stats.checkins = n
  } catch (err) {
    await logError(ctx, 'checkin', {}, err)
  }
  try {
    // "Is the other team missing?" in matches that started without a score (no_show_flow.ts).
    const n = await runNoShowPrompts(ctx.db, ctx.siteUrl, Date.now(), (matchId, err) => logError(ctx, 'no_show_prompt', { match_id: matchId }, err))
    if (n) ctx.stats.no_show_prompts = n
  } catch (err) {
    await logError(ctx, 'no_show_prompt', {}, err)
  }
  try {
    // Map vetoes: every change already redraws the post; this catches one that failed.
    const n = await runVetoPosts(ctx.db, ctx.siteUrl, (matchId, err) => logError(ctx, 'veto', { match_id: matchId }, err))
    if (n) ctx.stats.vetoes = n
  } catch (err) {
    await logError(ctx, 'veto', {}, err)
  }
  try {
    // #caster-claims, and telling both teams who casts their match (caster_flow.ts).
    const n = await runCasterClaims(ctx.db, ctx.channels, ctx.siteUrl, Date.now(), (matchId, err) => logError(ctx, 'caster_claims', { match_id: matchId }, err))
    if (n) ctx.stats.caster_claims = n
  } catch (err) {
    await logError(ctx, 'caster_claims', {}, err)
  }
  try {
    // #scrims and the private channels of set scrims (scrim_flow.ts).
    const n = await runScrims(ctx.db, ctx.channels, ctx.siteUrl, Date.now(), (scrimId, err) => logError(ctx, 'scrims', { scrim_id: scrimId }, err))
    if (n) ctx.stats.scrims = n
  } catch (err) {
    await logError(ctx, 'scrims', {}, err)
  }
  try {
    // Season awards: voting open, last day, winners (award_messages.ts decides what's due).
    const n = await runAwardPosts(ctx.db, ctx.channels.announcements, ctx.siteUrl)
    if (n) ctx.stats.awards = n
  } catch (err) {
    await logError(ctx, 'awards', {}, err)
  }
  try {
    // Mondays from noon ET: last week's recap (recap_messages.ts).
    const n = await runRecapPost(ctx.db, ctx.channels.announcements, ctx.siteUrl)
    if (n) ctx.stats.recap = n
  } catch (err) {
    await logError(ctx, 'recap', {}, err)
  }
  try {
    // Rule changes that went live on the site: one @everyone post in #rule-updates, else #announcements (rule_updates.ts).
    const n = await runRuleUpdates(ctx.db, ctx.channels, ctx.staffRole, ctx.siteUrl)
    if (n) ctx.stats.rule_updates = n
  } catch (err) {
    await logError(ctx, 'rule_updates', {}, err)
  }
  try {
    // The short version of the rules in #rules, edited in place (rules_summary.ts).
    const n = await runRulesSummary(ctx.db, ctx.channels.rules, ctx.siteUrl)
    if (n) ctx.stats.rules_summary = n
  } catch (err) {
    await logError(ctx, 'rules_summary', {}, err)
  }
  try {
    // Team applications Staff haven't answered after 24 and 48 hours (application_flow.ts).
    const n = await runApplicationNudges(ctx.db, ctx.channels, ctx.staffRole, ctx.siteUrl)
    if (n) ctx.stats.application_nudges = n
  } catch (err) {
    await logError(ctx, 'application_nudge', {}, err)
  }
  try {
    // #audit-log: manual staff actions since the last pass (audit_feed.ts).
    const n = await runAuditFeed(ctx.db, ctx.channels.audit, ctx.siteUrl)
    if (n) ctx.stats.audit_log = n
  } catch (err) {
    await logError(ctx, 'audit_log', {}, err)
  }
  try {
    // #transactions: roster moves on approved teams since the last pass (transactions_feed.ts).
    const n = await runTransactionsFeed(ctx.db, ctx.channels.transactions, ctx.siteUrl)
    if (n) ctx.stats.transactions = n
  } catch (err) {
    await logError(ctx, 'transactions', {}, err)
  }
  try {
    // #integrity: Player Integrity flags (integrity_feed.ts). Flags are recomputed once an hour (the
    // first pass of each hour); posts and outcome edits every pass.
    const n = await runIntegrityFeed(ctx.db, ctx.channels, ctx.siteUrl, { refresh: new Date().getUTCMinutes() < 5 })
    if (n) ctx.stats.integrity = n
  } catch (err) {
    await logError(ctx, 'integrity', {}, err)
  }
  // Boards last, so they already reflect results and changes handled above.
  Object.assign(ctx.stats, await syncBoards(ctx.db, ctx.channels, ctx.siteUrl, new Date(), (family, err) => logError(ctx, family, {}, err)))
  try {
    // The HSL 8s role for players of 8s matches settled in the last hour (eights_role.ts).
    const guildId = Deno.env.get('DISCORD_GUILD_ID')
    const n = guildId ? await runEightsRole(ctx.db, guildId) : 0
    if (n) ctx.stats.eights_role = n
  } catch (err) {
    await logError(ctx, 'eights_role', {}, err)
  }
  // Profile pictures and names: a small batch per run, oldest first (logins alone left them stale).
  try {
    const n = await refreshDiscordProfiles(ctx.db, 20)
    if (n) ctx.stats.profiles_checked = n
  } catch (err) {
    await logError(ctx, 'discord_profiles', {}, err)
  }
  return json({ ok: true, stats: ctx.stats })
})
