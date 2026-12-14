import { scorePlayer } from './siteSearch'
import type { CodRank } from './validation/profile'

/** What the Players and Free Agents pages show next to a name. */
export interface PlayerFacts {
  /** Ranked-play rank (rules 2.8–2.9). */
  rank: CodRank | null
  level: number
  /** This season's caster stats; null before their first counted map. */
  season: { kd: number; maps: number } | null
}

export interface ListedPlayer {
  name: string
  discordUsername: string | null
  activisionId: string | null
  isFreeAgent: boolean
  team: { name: string; tag: string } | null
}

export type DirectoryFilter = 'all' | 'team' | 'free'
export type DirectorySort = 'level' | 'kd' | 'name'

export const inFilter = (p: ListedPlayer, filter: DirectoryFilter): boolean =>
  filter === 'all' || (filter === 'team' ? p.team !== null : p.team === null && p.isFreeAgent)

/**
 * The Players list: filtered, then sorted. A search puts the best match first instead. Sorted by
 * K/D, players under `minMaps` (the leaderboard's bar) come after everyone with enough maps, so one
 * good map doesn't top the list; players with no stats come last.
 */
export function listPlayers<T extends ListedPlayer & { id: string }>(
  players: readonly T[],
  facts: ReadonlyMap<string, PlayerFacts>,
  opts: { search: string; filter: DirectoryFilter; sort: DirectorySort; minMaps: number },
): T[] {
  const byName = (a: T, b: T) => a.name.localeCompare(b.name, undefined, { sensitivity: 'base' })
  const shown = players.filter((p) => inFilter(p, opts.filter))
  if (opts.search.trim()) {
    return shown
      .map((p) => ({ p, score: scorePlayer(opts.search, p) }))
      .filter((r) => r.score > 0)
      .sort((a, b) => b.score - a.score || byName(a.p, b.p))
      .map((r) => r.p)
  }
  const tier = (p: T) => {
    const s = facts.get(p.id)?.season
    return !s ? 0 : s.maps >= opts.minMaps ? 2 : 1
  }
  const value = (p: T) => (opts.sort === 'level' ? (facts.get(p.id)?.level ?? 1) : (facts.get(p.id)?.season?.kd ?? 0))
  return shown.sort((a, b) =>
    opts.sort === 'name' ? byName(a, b) : (opts.sort === 'kd' ? tier(b) - tier(a) : 0) || value(b) - value(a) || byName(a, b),
  )
}
