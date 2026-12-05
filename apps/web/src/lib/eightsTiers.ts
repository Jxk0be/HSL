/**
 * 8s skill tiers (site only, owner decision Dec 5, 2026): a label for each player's 8s Elo.
 * Everyone starts at START_RATING; tiers are 100-point bands, and Iridescent is the top
 * IRIDESCENT_SPOTS players by Elo with at least IRIDESCENT_MIN_GAMES games. Players with fewer than
 * PLACEMENT_GAMES confirmed games show as Unranked (placements).
 */

export type TierId = 'bronze' | 'silver' | 'gold' | 'platinum' | 'diamond' | 'crimson' | 'iridescent'

export interface Tier {
  id: TierId
  name: string
  /** 1 (Bronze) to 7 (Iridescent): drives the tier mark. */
  level: number
  /** Lowest Elo in the band (null = no floor). */
  min: number | null
  /** Highest Elo in the band (null = no ceiling). */
  max: number | null
}

export const START_RATING = 1000
/** Matches the leaderboard's 1-game rule (owner decision, Dec 5, 2026: tier after the first game). */
export const PLACEMENT_GAMES = 1
export const IRIDESCENT_SPOTS = 3
export const IRIDESCENT_MIN_GAMES = 10

export const TIERS: readonly Tier[] = [
  { id: 'bronze', name: 'Bronze', level: 1, min: null, max: 799 },
  { id: 'silver', name: 'Silver', level: 2, min: 800, max: 899 },
  { id: 'gold', name: 'Gold', level: 3, min: 900, max: 999 },
  { id: 'platinum', name: 'Platinum', level: 4, min: 1000, max: 1099 },
  { id: 'diamond', name: 'Diamond', level: 5, min: 1100, max: 1199 },
  { id: 'crimson', name: 'Crimson', level: 6, min: 1200, max: null },
  { id: 'iridescent', name: 'Iridescent', level: 7, min: null, max: null },
]

const byId = new Map(TIERS.map((t) => [t.id, t]))
export const tierById = (id: TierId): Tier => byId.get(id)!

/** "Under 800", "800–899", "1200+", or the Iridescent rule. */
export function tierRange(t: Tier): string {
  if (t.id === 'iridescent') return `Top ${IRIDESCENT_SPOTS} · ${IRIDESCENT_MIN_GAMES}+ games`
  if (t.min == null) return `Under ${(t.max ?? 0) + 1}`
  if (t.max == null) return `${t.min}+`
  return `${t.min}–${t.max}`
}

/** The Elo band a rating falls in (never Iridescent). */
export function bandFor(rating: number): Tier {
  return TIERS.find((t) => t.id !== 'iridescent' && (t.min == null || rating >= t.min) && (t.max == null || rating <= t.max))!
}

export interface TierPlayer {
  user_id: string
  rating: number
  played: number
}

/** The players holding Iridescent: top IRIDESCENT_SPOTS by Elo among those with enough games. */
export function iridescentIds(players: readonly TierPlayer[]): Set<string> {
  const eligible = players
    .filter((p) => p.played >= IRIDESCENT_MIN_GAMES)
    .sort((a, b) => b.rating - a.rating || b.played - a.played || a.user_id.localeCompare(b.user_id))
  return new Set(eligible.slice(0, IRIDESCENT_SPOTS).map((p) => p.user_id))
}

/** A player's tier, or null while they're still in placements. */
export function tierFor(p: TierPlayer, iridescent: Set<string>): Tier | null {
  if (p.played < PLACEMENT_GAMES) return null
  if (iridescent.has(p.user_id)) return tierById('iridescent')
  return bandFor(p.rating)
}

/** Every player's tier (null = placements) plus how many players sit in each tier. */
export function assignTiers(players: readonly TierPlayer[]): { tiers: Map<string, Tier | null>; counts: Record<TierId, number>; placing: number } {
  const iridescent = iridescentIds(players)
  const tiers = new Map<string, Tier | null>()
  const counts = Object.fromEntries(TIERS.map((t) => [t.id, 0])) as Record<TierId, number>
  let placing = 0
  for (const p of players) {
    const t = tierFor(p, iridescent)
    tiers.set(p.user_id, t)
    if (t) counts[t.id] += 1
    else placing += 1
  }
  return { tiers, counts, placing }
}
