/**
 * Database reads and bot_events bookkeeping shared by discord-scheduler and the check-in buttons.
 * Service-role client only.
 */
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'
import type { MsgMatch, MsgTeam } from './match_messages.ts'

export interface BotTeam extends MsgTeam {
  channelId: string | null
  captainDiscordIds: string[]
}

export interface BotMatch extends MsgMatch {
  status: string
  /** 'regular' | 'playoff' | 'preseason'. */
  stage?: string
  homeSeries: number | null
  awaySeries: number | null
  winnerTeamId: string | null
  forfeitTeamId: string | null
  /** Both teams forfeited (no time agreed by the deadline). */
  doubleForfeit: boolean
  /** Team-scheduled and no time agreed yet: scheduledAt is only the deadline. */
  timeTbd: boolean
  /** Set = the Season 2 match week: every player checks in for themselves (checkin_flow.ts). */
  scheduleBy?: string | null
  broadcastUrl: string | null
  broadcastBy: string | null
  home: BotTeam
  away: BotTeam
}

export const MATCH_COLUMNS =
  'id, week, stage, status, scheduled_at, home_series, away_series, winner_team_id, forfeit_team_id, double_forfeit, time_tbd, schedule_by, broadcast_url, broadcast_by, ' +
  'home:teams!matches_home_team_id_fkey(id, name, tag, discord_channel_id, captain:profiles!teams_captain_id_fkey(discord_id), co:profiles!teams_co_captain_id_fkey(discord_id), co2:profiles!teams_co_captain_2_id_fkey(discord_id)), ' +
  'away:teams!matches_away_team_id_fkey(id, name, tag, discord_channel_id, captain:profiles!teams_captain_id_fkey(discord_id), co:profiles!teams_co_captain_id_fkey(discord_id), co2:profiles!teams_co_captain_2_id_fkey(discord_id))'

// deno-lint-ignore no-explicit-any
function toTeam(t: any): BotTeam {
  return {
    id: t.id,
    name: t.name,
    tag: t.tag,
    channelId: t.discord_channel_id ?? null,
    captainDiscordIds: [t.captain?.discord_id, t.co?.discord_id, t.co2?.discord_id].filter((x): x is string => Boolean(x)),
  }
}

// deno-lint-ignore no-explicit-any
export function toBotMatch(m: any): BotMatch {
  return {
    id: m.id,
    week: m.week,
    stage: m.stage,
    status: m.status,
    scheduledAt: m.scheduled_at,
    homeSeries: m.home_series,
    awaySeries: m.away_series,
    winnerTeamId: m.winner_team_id,
    forfeitTeamId: m.forfeit_team_id,
    doubleForfeit: Boolean(m.double_forfeit),
    timeTbd: Boolean(m.time_tbd),
    scheduleBy: m.schedule_by ?? null,
    broadcastUrl: m.broadcast_url,
    broadcastBy: m.broadcast_by,
    home: toTeam(m.home),
    away: toTeam(m.away),
  }
}

export async function loadMatch(db: SupabaseClient, id: string): Promise<BotMatch | null> {
  const { data, error } = await db.from('matches').select(MATCH_COLUMNS).eq('id', id).maybeSingle()
  if (error) throw error
  return data ? toBotMatch(data) : null
}

export const CHANNEL_KEYS = [
  'lfg',
  'recruiting',
  'scrims',
  'disputes',
  'results',
  'announcements',
  'admin',
  'audit',
  'integrity',
  'applications',
  'caster_claims',
  'rules',
  'rule_updates',
  'rosters',
  'standings',
  'schedule',
  'subs',
  'potw',
  'achievements',
  'pickem',
  'transactions',
  'eights',
  'eights_team_a',
  'eights_team_b',
] as const
export type ChannelKey = (typeof CHANNEL_KEYS)[number]
/**
 * Channel ids set in Admin -> Discord. lfg is #free-agents, recruiting is #teams-recruiting; rosters/standings/schedule/subs/potw
 * are the live boards (#team-rosters, #standings, #match-schedule, #sub-board, #player-of-the-week).
 * scrims is #scrims (scrim_flow.ts), created by the bot next to #teams-recruiting.
 * rules is #rules: the server rules and the short version of the rulebook (rules_summary.ts).
 * rule_updates is #rule-updates (rule changes, pinging everyone; rule_updates.ts); without it they go to #announcements.
 * caster_claims is the private #caster-claims channel (caster_flow.ts), created by the bot under #admin-only's category.
 * audit is #audit-log (every manual staff action, audit_feed.ts).
 * integrity is #integrity (Player Integrity flags, integrity_feed.ts; created by the bot under #admin-only's category).
 * applications is the private #team-applications channel (application_flow.ts); without it those posts go to #admin-only.
 * achievements is the optional #achievements channel (Epic and Legendary unlocks, every 10th level; unlock_flow.ts).
 * transactions is the optional #transactions channel (roster moves on approved teams, transactions_feed.ts).
 * pickem is the optional #pickem channel (pickem_flow.ts); without it those posts go to #announcements.
 * eights is the 8s text channel (#lf-8s); eights_team_a / eights_team_b are the 8s team voice channels.
 */
export type ChannelSettings = Record<ChannelKey, string | null>

/** Discord ids of a team's current roster (emergency subs excluded), for whole-team pings. */
export async function loadRosterDiscordIds(db: SupabaseClient, teamId: string): Promise<string[]> {
  const { data } = await db
    .from('team_members')
    .select('profile:profiles(discord_id)')
    .eq('team_id', teamId)
    .is('left_at', null)
    .eq('is_emergency', false)
  // deno-lint-ignore no-explicit-any
  return (data ?? []).map((r: any) => r.profile?.discord_id as string | null).filter((x): x is string => Boolean(x))
}

/**
 * The HSL Staff role id (stored by discord-sync in app_settings.discord.roles.staff), for staff pings.
 * Every Admin (owner) and Staff (admin) member has it; roles.admin is the Admin-only role.
 */
export async function loadStaffRoleId(db: SupabaseClient): Promise<string | null> {
  const { data } = await db.from('app_settings').select('value').eq('key', 'discord').maybeSingle()
  // deno-lint-ignore no-explicit-any
  return ((data?.value as any)?.roles?.staff as string | undefined) ?? null
}

export async function loadChannels(db: SupabaseClient): Promise<ChannelSettings> {
  const { data } = await db.from('app_settings').select('value').eq('key', 'discord_channels').maybeSingle()
  const v = (data?.value ?? {}) as Partial<Record<ChannelKey, string>>
  return Object.fromEntries(CHANNEL_KEYS.map((k) => [k, v[k] || null])) as ChannelSettings
}

/** Claim a post before sending it. Returns the event id, or null if it was already claimed. */
export async function claimEvent(db: SupabaseClient, matchId: string, teamId: string | null, kind: string): Promise<number | null> {
  const { data, error } = await db.from('bot_events').insert({ match_id: matchId, team_id: teamId, kind }).select('id').single()
  if (error) {
    if (error.code === '23505') return null
    throw error
  }
  return data.id as number
}

export async function recordEvent(db: SupabaseClient, id: number, channelId: string, messageId: string) {
  await db.from('bot_events').update({ discord_channel_id: channelId, discord_message_id: messageId }).eq('id', id)
}

/** Release a claim so the next run retries (the post failed). */
export async function releaseEvent(db: SupabaseClient, id: number) {
  await db.from('bot_events').delete().eq('id', id)
}

export async function findEvent(db: SupabaseClient, matchId: string, teamId: string | null, kind: string) {
  let q = db.from('bot_events').select('id, discord_channel_id, discord_message_id').eq('match_id', matchId).eq('kind', kind)
  q = teamId ? q.eq('team_id', teamId) : q.is('team_id', null)
  const { data } = await q.maybeSingle()
  return data as { id: number; discord_channel_id: string | null; discord_message_id: string | null } | null
}

/** A playoff match has a result: standings count it too, so the "Top 8" line no longer fits the order. */
export async function playoffsStarted(db: SupabaseClient, seasonId: string): Promise<boolean> {
  const { data, error } = await db.from('matches').select('id').eq('season_id', seasonId).eq('stage', 'playoff').in('status', ['confirmed', 'forfeit']).limit(1)
  if (error) throw error
  return (data ?? []).length > 0
}
