/**
 * 8s skill tiers (site only, owner decision Dec 5, 2026): a label for each player's 8s Elo.
 * Everyone starts at START_RATING; tiers are 100-point bands, and Iridescent is the top
 * IRIDESCENT_SPOTS players by Elo with at least IRIDESCENT_MIN_GAMES games. Players with fewer than
 * PLACEMENT_GAMES confirmed games show as Unranked (placements).
 */

import { ordinal } from '@/lib/ordinal'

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
  /** Text color for the tier name (AA on every surface, 4.8:1 or better). */
  color: string
  /** Light-to-dark fill for the tinted emblem (and the Iridescent name). */
  fill: string
}

export const START_RATING = 1000
/** Matches the leaderboard's 1-game rule (owner decision, Dec 5, 2026: tier after the first game). */
export const PLACEMENT_GAMES = 1
export const IRIDESCENT_SPOTS = 3
/** Also written into the SQL of eights_player_card() (iridescent_place): change both together. */
export const IRIDESCENT_MIN_GAMES = 10

const shade = (light: string, mid: string, dark: string) => `linear-gradient(180deg, ${light} 0%, ${mid} 55%, ${dark} 100%)`

export const TIERS: readonly Tier[] = [
  { id: 'bronze', name: 'Bronze', level: 1, min: null, max: 799, color: '#C98A5B', fill: shade('#E8B58C', '#C98A5B', '#7A4A2A') },
  { id: 'silver', name: 'Silver', level: 2, min: 800, max: 899, color: '#BFC5CE', fill: shade('#F4F6F8', '#BFC5CE', '#6E7580') },
  { id: 'gold', name: 'Gold', level: 3, min: 900, max: 999, color: '#D5A945', fill: shade('#F3D98A', '#D5A945', '#8A6A1E') },
  { id: 'platinum', name: 'Platinum', level: 4, min: 1000, max: 1099, color: '#6FD0C6', fill: shade('#C4F2EC', '#6FD0C6', '#2F7F78') },
  { id: 'diamond', name: 'Diamond', level: 5, min: 1100, max: 1199, color: '#7DB2FF', fill: shade('#D3E5FF', '#7DB2FF', '#3A63C4') },
  { id: 'crimson', name: 'Crimson', level: 6, min: 1200, max: null, color: '#EE5D6C', fill: shade('#FF9AA4', '#EE5D6C', '#8E1F2C') },
  {
    id: 'iridescent',
    name: 'Iridescent',
    level: 7,
    min: null,
    max: null,
    color: '#D99BF0',
    fill: 'linear-gradient(135deg, #7DE2FF 0%, #D99BF0 35%, #FFB6A0 65%, #F3D98A 100%)',
  },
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

/** The one tier rule, shared by the /8s leaderboard and the player page. */
function pickTier(rating: number, played: number, holdsIridescent: boolean): Tier | null {
  if (played < PLACEMENT_GAMES) return null
  return holdsIridescent ? tierById('iridescent') : bandFor(rating)
}

/** A player's tier, or null while they're still in placements. */
export function tierFor(p: TierPlayer, iridescent: Set<string>): Tier | null {
  return pickTier(p.rating, p.played, iridescent.has(p.user_id))
}

/** One player's 8s record from eights_player_card(). */
export interface EightsCard {
  played: number
  wins: number
  losses: number
  win_pct: number
  rating: number
  /** Their # on the 8s leaderboard. */
  place: number
  /** Place among players with IRIDESCENT_MIN_GAMES games (the order iridescentIds() uses), null with fewer. */
  iridescent_place: number | null
}

/** The same tier the /8s page gives this player, without loading the whole leaderboard. */
export function tierForCard(c: EightsCard | null): Tier | null {
  if (!c) return null
  return pickTier(c.rating, c.played, c.iridescent_place != null && c.iridescent_place <= IRIDESCENT_SPOTS)
}

/** "1,142 Elo · 5th" */
export const eloLine = (c: EightsCard) => `${c.rating.toLocaleString('en-US')} Elo · ${ordinal(c.place)}`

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
