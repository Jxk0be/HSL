/**
 * Player Integrity helpers (pure; tested in __tests__/integrity.spec.ts). Flags come from
 * integrity_candidates() in Postgres: 65% K/D percentile + 35% map win % percentile within the
 * player's division; 90+ (95+ in the top or only division) is "far above", 10 or less (only when a
 * lower division exists) is "far below".
 */

export function directionLabel(direction: 'high' | 'low', division: string | null): string {
  const where = division ? `the ${division} division` : 'their division'
  return direction === 'high' ? `Far above ${where}` : `Far below ${where}`
}

export function kdOf(kills: number, deaths: number): string {
  return (deaths === 0 ? kills : kills / deaths).toFixed(2)
}

export function winPctOf(wins: number, maps: number): string {
  return `${maps ? Math.round((wins / maps) * 100) : 0}%`
}

const RANKS: Record<string, string> = { top250: 'Top 250' }
export function rankLabel(rank: string | null): string {
  if (!rank) return 'Not set'
  return RANKS[rank] ?? rank.charAt(0).toUpperCase() + rank.slice(1)
}

/** Discord profile link (opens the profile, where "Message" starts a DM). */
export function discordProfileUrl(discordId: string | null): string | null {
  return discordId && /^\d{5,25}$/.test(discordId) ? `https://discord.com/users/${discordId}` : null
}

/** What "Temporarily restrict from season" does, in plain words, for the confirm dialog. */
export function restrictConsequences(p: { team: { name: string; captain: boolean; co_captain: boolean } | null }): string[] {
  const lines: string[] = []
  if (p.team) {
    lines.push(`They come off ${p.team.name} right away. Their Discord team role and channel access go with it.`)
    if (p.team.captain) lines.push('They captain the team: the co-captain takes over, or the team has no captain until Staff pick one.')
    else if (p.team.co_captain) lines.push('They lose the co-captaincy.')
  } else {
    lines.push("They aren't on a team right now.")
  }
  lines.push('Their free agent post comes down and pending invites to them are canceled.')
  lines.push("They can't join, be invited to or be added to any team until an Admin lifts the restriction.")
  lines.push("The player isn't messaged. The public audit log shows the restriction but not your reason.")
  return lines
}

export type HistoryFilter = 'all' | 'valid' | 'restricted' | 'lifted'

/** Outcome of a reviewed flag: valid, still restricted, or restricted then lifted. */
export function historyOutcome(e: { status: 'valid' | 'restricted'; lifted_at: string | null }): Exclude<HistoryFilter, 'all'> {
  return e.status === 'valid' ? 'valid' : e.lifted_at ? 'lifted' : 'restricted'
}

/** History rows matching the outcome filter and a search over names, team and season. */
export function filterHistory<
  T extends {
    status: 'valid' | 'restricted'
    lifted_at: string | null
    season: string
    team: { name: string; tag: string } | null
    player: { discord_username: string | null; activision_id: string | null }
  },
>(rows: readonly T[], filter: HistoryFilter, search: string): T[] {
  const q = search.trim().toLowerCase()
  return rows.filter((r) => {
    if (filter !== 'all' && historyOutcome(r) !== filter) return false
    if (!q) return true
    return [r.player.discord_username, r.player.activision_id, r.team?.name, r.team?.tag, r.season].some((v) => v?.toLowerCase().includes(q))
  })
}
