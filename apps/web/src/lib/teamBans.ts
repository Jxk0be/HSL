/**
 * Teams banned from the league (admin_ban_team) and the players on them when they were banned.
 * Pure lookups for the "Banned" marks across the site; the data comes from banned_teams().
 */
export interface TeamBan {
  teamId: string
  seasonId: string
  name: string
  tag: string
  bannedAt: string
  reason: string
  userIds: string[]
}

export interface BanLookup {
  byTeam: Map<string, TeamBan>
  byUser: Map<string, TeamBan>
}

export interface BannedTeamRow {
  team_id: string
  season_id: string
  name: string
  tag: string
  banned_at: string
  reason: string | null
  user_ids: string[] | null
}

export function toTeamBan(r: BannedTeamRow): TeamBan {
  return {
    teamId: r.team_id,
    seasonId: r.season_id,
    name: r.name,
    tag: r.tag,
    bannedAt: r.banned_at,
    reason: r.reason ?? '',
    userIds: r.user_ids ?? [],
  }
}

/** Newest ban wins for a player who was on several banned teams. */
export function buildBanLookup(bans: TeamBan[]): BanLookup {
  const byTeam = new Map<string, TeamBan>()
  const byUser = new Map<string, TeamBan>()
  const sorted = [...bans].sort((a, b) => a.bannedAt.localeCompare(b.bannedAt))
  for (const b of sorted) {
    byTeam.set(b.teamId, b)
    for (const u of b.userIds) byUser.set(u, b)
  }
  return { byTeam, byUser }
}

/** The line under a banned team or player: "Banned from the league with Team X [TX]: reason". */
export function banLine(ban: TeamBan, forPlayer = false): string {
  const who = forPlayer ? `Banned from the league with ${ban.name} [${ban.tag}]` : 'Banned from the league'
  return ban.reason ? `${who}: ${ban.reason}` : who
}

/** The confirm box takes the tag, ignoring case and outer spaces (as admin_ban_team does). */
export function tagMatches(typed: string, tag: string): boolean {
  return typed.trim().toLowerCase() === tag.toLowerCase()
}
