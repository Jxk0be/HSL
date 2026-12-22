/**
 * Player Integrity helpers (pure; tested in __tests__/integrity.spec.ts). Flags come from
 * integrity_candidates() in Postgres: 65% K/D percentile + 35% map win % percentile within the
 * player's division; 90+ (95+ in the top or only division) is "far above", 10 or less (only when a
 * lower division exists) is "far below".
 */

import { RANK_LABELS, type CodRank } from '@/lib/validation/profile'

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

export function rankLabel(rank: string | null): string {
  if (!rank) return 'Not set'
  return RANK_LABELS[rank as CodRank] ?? rank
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

export type HistoryFilter = 'all' | 'valid' | 'restricted' | 'lifted' | 'reverted'

/** Stat flags end valid or restricted; rank changes end ok ("Rank checks out") or reverted. */
type HistoryStatus = 'valid' | 'restricted' | 'ok' | 'reverted'

/** Outcome of a review: valid (a rank that checked out too), restricted, lifted, or the old rank put back. */
export function historyOutcome(e: { status: HistoryStatus; lifted_at?: string | null }): Exclude<HistoryFilter, 'all'> {
  if (e.status === 'valid' || e.status === 'ok') return 'valid'
  if (e.status === 'reverted') return 'reverted'
  return e.lifted_at ? 'lifted' : 'restricted'
}

/** Reviewed stat flags and checked rank changes in one list, latest review first. */
export function mergeHistory<
  F extends { reviewed_at: string | null },
  C extends { reviewed_at: string | null; team_then: { name: string; tag: string } | null },
>(flags: readonly F[], changes: readonly C[]) {
  const at = (r: { reviewed_at: string | null }) => (r.reviewed_at ? Date.parse(r.reviewed_at) : 0)
  return [
    ...flags.map((f) => ({ ...f, kind: 'flag' as const })),
    // Rank changes belong to no season (they're checked all year).
    ...changes.map((c) => ({ ...c, kind: 'rank' as const, season: null, team: c.team_then, lifted_at: null })),
  ].sort((a, b) => at(b) - at(a))
}

/** History rows matching the outcome filter and a search over names, team and season. */
export function filterHistory<
  T extends {
    status: HistoryStatus
    lifted_at: string | null
    season: string | null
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

/**
 * Rank order for rank-change checks (mirrors public.rank_step): the old "Crimson" counts as
 * Crimson 1.
 */
const RANK_STEPS: Record<CodRank, number> = {
  bronze: 1,
  silver: 2,
  gold: 3,
  platinum: 4,
  diamond: 5,
  crimson: 6,
  crimson_1: 6,
  crimson_2: 7,
  crimson_3: 8,
  iridescent: 9,
  top250: 10,
}

export function rankStep(rank: CodRank): number {
  return RANK_STEPS[rank]
}

/**
 * Which rank changes the Integrity Director checks (mirrors public.rank_change_kind): any drop,
 * and a rise of 2+ steps ("jump"). A one-step rise, a first rank and an old Crimson player
 * choosing their tier are null.
 */
export function rankChangeKind(from: CodRank | null, to: CodRank | null): 'drop' | 'jump' | null {
  if (!from || !to || from === to) return null
  if (from === 'crimson' && (to === 'crimson_1' || to === 'crimson_2' || to === 'crimson_3')) return null
  const d = rankStep(to) - rankStep(from)
  if (d < 0) return 'drop'
  return d >= 2 ? 'jump' : null
}

/** "Crimson 3 → Crimson 1 (down 2 steps)". */
export function rankChangeText(c: { from_rank: string; to_rank: string; steps: number }): string {
  const n = Math.abs(c.steps)
  return `${rankLabel(c.from_rank)} → ${rankLabel(c.to_rank)} (${c.steps < 0 ? 'down' : 'up'} ${n} ${n === 1 ? 'step' : 'steps'})`
}
