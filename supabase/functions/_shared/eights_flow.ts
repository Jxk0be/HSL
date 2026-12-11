/**
 * 8s I/O: loading queue and match data, posting and redrawing the match post, moving players into
 * the team voice channels, and pinging admins on a dispute. Rules live in the eights_* database
 * functions; messages in eights.ts.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import {
  deleteMessage,
  discordErrorCode,
  editMessage,
  getChannelMessages,
  moveMember,
  NOT_IN_VOICE,
  sendMessage,
  UNKNOWN_CHANNEL,
  UNKNOWN_MESSAGE,
} from './discord.ts'

/** Discord's "Invalid Form Body" (a field it refuses, e.g. a link button's URL). */
const INVALID_FORM_BODY = 50035
import { boardHash } from './boards.ts'
import {
  disputeAlert,
  FORMATS,
  matchPost,
  pickTeam,
  planQueueBump,
  queueBoard,
  TEAM_METHODS,
  type EightsMatch,
  type EightsPlayer,
  type BestOf,
  type LeaderboardRow,
  type SeriesMap,
  type Team,
  type TeamMethod,
} from './eights.ts'
import { withAdminPing } from './admin_alerts.ts'
import { loadStaffRoleId, type ChannelSettings } from './match_data.ts'

/** SQL eights_start_rating(). */
const START_RATING = 1000

// deno-lint-ignore no-explicit-any
const toPlayer = (userId: string, p: any): EightsPlayer => ({
  userId,
  name: p?.activision_id ?? p?.discord_username ?? 'Player',
  discordId: p?.discord_id ?? null,
})

export async function loadQueue(db: SupabaseClient): Promise<EightsPlayer[]> {
  const { data, error } = await db
    .from('eights_queue')
    .select('user_id, joined_at, profile:profiles(activision_id, discord_username, discord_id)')
    .gte('joined_at', new Date(Date.now() - 2 * 3600_000).toISOString()) // stale spots are dropped on the next join
    .order('joined_at')
  if (error) throw error
  // deno-lint-ignore no-explicit-any
  return ((data ?? []) as any[]).map((r) => toPlayer(r.user_id, r.profile))
}

export type LoadedMatch = EightsMatch & { channelId: string | null; messageId: string | null }

export async function loadEightsMatch(db: SupabaseClient, id: string): Promise<LoadedMatch | null> {
  const { data, error } = await db
    .from('eights_matches')
    .select(
      'id, number, status, winner, map_name, mode_name, channel_id, message_id, vote_ends_at, resolved_by, ' +
        'team_method, captain_a, captain_b, pick_number, pick_ends_at, vote_stage, best_of, maps, ' +
        'players:eights_players(user_id, team, rating_before, rating_change, profile:profiles(activision_id, discord_username, discord_id, elo:eights_ratings(rating)))',
    )
    .eq('id', id)
    .maybeSingle()
  if (error) throw error
  if (!data) return null
  // Reports, votes and cancel requests reference eights_players (match_id, user_id), not
  // eights_matches, so PostgREST can't embed them here: read them by match_id instead.
  const [reports, votes, teamVotes, formatVotes, cancels] = await Promise.all([
    db.from('eights_reports').select('user_id, winner').eq('match_id', id),
    db.from('eights_votes').select('mode_id').eq('match_id', id),
    db.from('eights_team_votes').select('method').eq('match_id', id),
    db.from('eights_format_votes').select('best_of').eq('match_id', id),
    db.from('eights_cancel_requests').select('user_id').eq('match_id', id),
  ])
  for (const r of [reports, votes, teamVotes, formatVotes, cancels]) if (r.error) throw r.error
  const m = {
    // deno-lint-ignore no-explicit-any
    ...(data as any),
    reports: reports.data,
    votes: votes.data,
    team_votes: teamVotes.data,
    format_votes: formatVotes.data,
    cancels: cancels.data,
  }
  // deno-lint-ignore no-explicit-any
  const players = (m.players ?? []) as any[]
  const teamOf = new Map(players.map((p) => [p.user_id as string, p.team as Team]))
  const byName = (a: EightsPlayer, b: EightsPlayer) => a.name.localeCompare(b.name)
  // deno-lint-ignore no-explicit-any
  const rated = (p: any): EightsPlayer => {
    const elo = Array.isArray(p.profile?.elo) ? p.profile.elo[0] : p.profile?.elo
    return {
      ...toPlayer(p.user_id, p.profile),
      rating: p.rating_before ?? elo?.rating ?? START_RATING,
      ratingChange: p.rating_change ?? null,
    }
  }

  let vote: EightsMatch['vote']
  if (m.status === 'voting') {
    const stage = m.vote_stage === 'format' ? 'format' : 'mode'
    const { data: modes, error: modesError } = await db.rpc(stage === 'format' ? 'eights_bo3_modes' : 'eights_vote_modes')
    if (modesError) throw modesError
    // deno-lint-ignore no-explicit-any
    const cast = ((m.votes ?? []) as any[]).map((v) => v.mode_id as string)
    // deno-lint-ignore no-explicit-any
    const methods = ((m.team_votes ?? []) as any[]).map((v) => v.method as TeamMethod)
    // deno-lint-ignore no-explicit-any
    const formats = ((m.format_votes ?? []) as any[]).map((v) => Number(v.best_of))
    // deno-lint-ignore no-explicit-any
    const modeRows = (modes ?? []) as any[]
    vote = {
      endsAt: m.vote_ends_at,
      stage,
      options:
        stage === 'mode'
          ? modeRows.map((o) => ({ modeId: o.id, name: o.name, votes: cast.filter((id) => id === o.id).length }))
          : [],
      methods: TEAM_METHODS.map((t) => ({ method: t.method, votes: methods.filter((x) => x === t.method).length })),
      formats: FORMATS.map((f) => ({ bestOf: f.bestOf, votes: formats.filter((x) => x === f.bestOf).length })),
      bo3Modes: stage === 'format' ? modeRows.map((o) => o.name as string) : undefined,
    }
  }

  return {
    vote,
    teamMethod: m.team_method ?? null,
    bestOf: m.best_of === 1 || m.best_of === 3 ? (m.best_of as BestOf) : null,
    // deno-lint-ignore no-explicit-any
    maps: ((m.maps ?? []) as any[]).map((x): SeriesMap => ({ number: Number(x.number), mode: x.mode, map: x.map })),
    draft:
      m.status === 'drafting' || m.team_method === 'captains'
        ? { picking: pickTeam(m.pick_number ?? 0), captainA: m.captain_a, captainB: m.captain_b, endsAt: m.pick_ends_at }
        : undefined,
    cancelRequests: (m.cancels ?? []).length,
    // A vote cancel leaves resolved_by empty; an admin cancel records the admin.
    cancelledByVote: m.status === 'cancelled' && !m.resolved_by,
    id: m.id,
    number: m.number,
    status: m.status,
    winner: m.winner,
    mapName: m.map_name,
    modeName: m.mode_name,
    channelId: m.channel_id,
    messageId: m.message_id,
    teamA: players.filter((p) => p.team === 'a').map(rated).sort(byName),
    teamB: players.filter((p) => p.team === 'b').map(rated).sort(byName),
    pool: players
      .filter((p) => !p.team)
      .map(rated)
      .sort((a, b) => (b.rating ?? 0) - (a.rating ?? 0) || byName(a, b)),
    // deno-lint-ignore no-explicit-any
    reports: ((m.reports ?? []) as any[]).map((r) => ({ userId: r.user_id, team: teamOf.get(r.user_id) ?? 'a', winner: r.winner })),
  }
}

export async function loadLeaderboard(db: SupabaseClient, limit = 100): Promise<LeaderboardRow[]> {
  const { data, error } = await db.rpc('eights_leaderboard', { p_limit: limit })
  if (error) throw error
  // deno-lint-ignore no-explicit-any
  return ((data ?? []) as any[]).map((r) => ({
    name: r.name,
    discordId: r.discord_id,
    wins: Number(r.wins),
    losses: Number(r.losses),
    played: Number(r.played),
    winPct: Number(r.win_pct),
    rating: Number(r.rating),
    ranked: Boolean(r.ranked),
  }))
}

const QUEUE_KEY = 'eights:queue'
const siteUrl = () => (Deno.env.get('SITE_URL') ?? '').replace(/\/+$/, '')

/**
 * Makes the queue post the newest message in #lf-8s, up to date: edits it in place when it already
 * is the newest message, otherwise deletes it (and any stray copies) and posts it again. There is
 * no gateway, so chat isn't seen as it happens: eights_tick calls this every 15 seconds, and every
 * join, leave and new match calls it straight away. Its message id lives in discord_boards.
 */
export async function bumpQueueBoard(db: SupabaseClient, channelId: string): Promise<boolean> {
  const queue = await loadQueue(db)
  const payload = queueBoard(queue, siteUrl())
  const hash = await boardHash(payload)
  const { data: row } = await db
    .from('discord_boards')
    .select('channel_id, message_id, content_hash')
    .eq('key', QUEUE_KEY)
    .maybeSingle()
  const stored = row?.channel_id === channelId ? (row.message_id as string) : null
  const plan = planQueueBump(await getChannelMessages(channelId, 10), Deno.env.get('DISCORD_APP_ID') ?? '', stored)

  const gone = (err: unknown) => [UNKNOWN_MESSAGE, UNKNOWN_CHANNEL].includes(discordErrorCode(err) ?? 0)
  for (const id of plan.deleteIds) {
    await deleteMessage(channelId, id).catch((err) => {
      if (!gone(err)) throw err
    })
  }
  if (row && row.channel_id !== channelId) await deleteMessage(row.channel_id, row.message_id).catch(() => {}) // channel moved

  let messageId = plan.keepId
  if (messageId && messageId === stored && row?.content_hash === hash) return false
  // Discord refuses link buttons to some addresses (Invalid Form Body): use a text link instead.
  const write = async (p: typeof payload) => {
    if (messageId) await editMessage(channelId, messageId, p)
    else messageId = (await sendMessage(channelId, p)).id
  }
  try {
    await write(payload)
  } catch (err) {
    if (discordErrorCode(err) !== INVALID_FORM_BODY) throw err
    console.warn('8s queue: Discord refused the site link button, using a text link', err)
    await write(queueBoard(queue, siteUrl(), { linkButton: false }))
  }
  await db.from('discord_boards').upsert({
    key: QUEUE_KEY,
    channel_id: channelId,
    message_id: messageId,
    content_hash: hash,
    keep: false,
    updated_at: new Date().toISOString(),
  })
  return true
}

/** Redraws the queue post now (after a join, leave or new match) instead of waiting for the tick. */
export async function refreshQueueBoard(db: SupabaseClient, channels: ChannelSettings): Promise<void> {
  if (!channels.eights) return
  await bumpQueueBoard(db, channels.eights)
}

/** What a drawn post depends on that changes after it's live: status, winner and how many reported. */
async function matchStamp(db: SupabaseClient, matchId: string): Promise<string | null> {
  const [m, r] = await Promise.all([
    db.from('eights_matches').select('status, winner').eq('id', matchId).maybeSingle(),
    db.from('eights_reports').select('user_id', { count: 'exact', head: true }).eq('match_id', matchId),
  ])
  if (m.error || r.error || !m.data) return null
  return `${m.data.status}|${m.data.winner ?? ''}|${r.count ?? 0}`
}

/**
 * Redraws the match post (report counts, result). Several presses can redraw at once, and a redraw
 * that read the match just before the deciding report could land last and leave a settled match
 * looking live (8s match #13, Dec 8, 2026). So after editing, check the match again and draw it
 * again if it changed meanwhile (up to 3 times): whichever redraw finishes last is then current.
 */
export async function refreshMatchPost(db: SupabaseClient, matchId: string): Promise<LoadedMatch | null> {
  let m: LoadedMatch | null = null
  for (let i = 0; i < 3; i++) {
    const before = await matchStamp(db, matchId)
    m = await loadEightsMatch(db, matchId)
    if (!m?.channelId || !m.messageId) return m
    await editMessage(m.channelId, m.messageId, matchPost(m))
    const after = await matchStamp(db, matchId)
    if (before !== null && before === after) return m
  }
  return m
}

export interface MoveResult {
  moved: number
  notInVoice: number
}

/**
 * Teams are final (the vote or the draft is done): move everyone who is in voice into their team's
 * channel, once per match (claimed with teams_moved_at). People not in voice join themselves.
 * Returns null if the match isn't live yet or was already moved.
 */
export async function moveTeams(db: SupabaseClient, matchId: string, channels: ChannelSettings): Promise<MoveResult | null> {
  const { data: claimed, error } = await db
    .from('eights_matches')
    .update({ teams_moved_at: new Date().toISOString() })
    .eq('id', matchId)
    .eq('status', 'live')
    .is('teams_moved_at', null)
    .select('id')
  if (error) throw error
  if (!claimed?.length) return null
  const m = await loadEightsMatch(db, matchId)
  if (!m) return null

  let moved = 0
  let notInVoice = 0
  const guildId = Deno.env.get('DISCORD_GUILD_ID')
  const targets: [EightsPlayer[], string | null][] = [
    [m.teamA, channels.eights_team_a],
    [m.teamB, channels.eights_team_b],
  ]
  for (const [team, voiceId] of targets) {
    if (!guildId || !voiceId) continue
    for (const p of team) {
      if (!p.discordId) continue
      try {
        await moveMember(guildId, p.discordId, voiceId, `8s match #${m.number}`)
        moved++
      } catch (err) {
        if (discordErrorCode(err) === NOT_IN_VOICE) notInVoice++
        else console.error('8s voice move failed', p.discordId, err)
      }
    }
  }
  return { moved, notInVoice }
}

/** Redraws the post and, if the teams just became final, moves the players. */
export async function advanceMatch(db: SupabaseClient, matchId: string, channels: ChannelSettings): Promise<EightsMatch | null> {
  const m = await refreshMatchPost(db, matchId)
  if (m?.status === 'live') await moveTeams(db, matchId, channels)
  return m
}

/**
 * A full queue became a match: post it in #lf-8s (pinging the 8). Teams come from the vote, so
 * players are moved later (moveTeams), unless the vote was skipped and the match is already live.
 */
export async function startMatch(db: SupabaseClient, matchId: string, channels: ChannelSettings): Promise<EightsMatch | null> {
  const m = await loadEightsMatch(db, matchId)
  if (!m) return null
  if (channels.eights) {
    const msg = await sendMessage(channels.eights, matchPost(m))
    await db.from('eights_matches').update({ channel_id: channels.eights, message_id: msg.id }).eq('id', m.id)
    // The match post is now the newest message: put the queue back under it.
    await bumpQueueBoard(db, channels.eights).catch((err) => console.error('8s queue board failed', err))
  }
  if (m.status === 'live') await moveTeams(db, matchId, channels)
  return m
}

/**
 * Unsettled matches with no post (the first post failed): post them now, then move the players if
 * the teams are final. Matches younger than 30s are left to the join handler that is posting them.
 */
export async function postMissingMatches(db: SupabaseClient, channels: ChannelSettings): Promise<number> {
  if (!channels.eights) return 0
  const { data, error } = await db
    .from('eights_matches')
    .select('id')
    .is('message_id', null)
    .in('status', ['voting', 'drafting', 'live', 'disputed'])
    .lt('created_at', new Date(Date.now() - 30_000).toISOString())
  if (error) throw error
  for (const row of data ?? []) await startMatch(db, row.id as string, channels)
  return data?.length ?? 0
}

/** Pings HSL Staff in #admin-only with buttons to settle the match. */
export async function alertAdmins(db: SupabaseClient, m: EightsMatch, channels: ChannelSettings): Promise<boolean> {
  if (!channels.admin) return false
  await sendMessage(channels.admin, withAdminPing(disputeAlert(m), await loadStaffRoleId(db)))
  return true
}
