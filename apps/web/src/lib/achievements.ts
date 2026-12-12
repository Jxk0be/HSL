/**
 * Achievements, XP and levels: the pure part (docs/achievements-levels-plan.md). The database works
 * out progress and unlocks every 2 minutes; this only orders, filters and words them.
 */
import { START_RATING } from '@/lib/eightsTiers'

export const RARITIES = ['common', 'rare', 'epic', 'legendary'] as const
export type Rarity = (typeof RARITIES)[number]
export const RARITY_LABELS: Record<Rarity, string> = { common: 'Common', rare: 'Rare', epic: 'Epic', legendary: 'Legendary' }

export const MAX_PINS = 5

/** One row of achievements_for(player). */
export interface Achievement {
  id: string
  name: string
  /** The challenge, in words. */
  description: string
  metric: string
  target: number
  rarity: Rarity
  icon: string
  imageUrl: string | null
  /** Retired ones are only listed for players who hold them. */
  active: boolean
  sortOrder: number
  xp: number
  progress: number
  unlockedAt: string | null
  pinned: number | null
}

/** player_xp(player): `needs` is null at the top level. */
export interface LevelInfo {
  level: number
  xp: number
  into: number
  needs: number | null
}

const rarityRank = (a: Achievement) => RARITIES.indexOf(a.rarity)

/** How far along, 0 to 1. Everyone's 8s Elo starts at 1000, so that goal counts from there. */
export function ratio(a: Achievement): number {
  if (a.unlockedAt) return 1
  const floor = a.metric === 'eights_peak_elo' && a.target > START_RATING ? START_RATING : 0
  return Math.min(1, Math.max(0, (a.progress - floor) / (a.target - floor)))
}

const num = (a: Achievement, n: number) =>
  a.metric === 'kd_in_map' ? n.toFixed(2) : n.toLocaleString('en-US', { maximumFractionDigits: 0 })

/** "31 / 40", or null when there's nothing to count (Staff give those by hand). */
export function progressText(a: Achievement): string | null {
  return a.metric === 'manual' ? null : `${num(a, a.progress)} / ${num(a, a.target)}`
}

/** Latest first; achievements unlocked in the same pass go rarest first, then in list order. */
function byUnlocked(a: Achievement, b: Achievement): number {
  return Date.parse(b.unlockedAt!) - Date.parse(a.unlockedAt!) || rarityRank(b) - rarityRank(a) || a.sortOrder - b.sortOrder
}
const byCloseness = (a: Achievement, b: Achievement) => ratio(b) - ratio(a) || a.sortOrder - b.sortOrder

/** The player's pins, in their order. */
export const pinnedIds = (list: readonly Achievement[]): string[] =>
  list
    .filter((a) => a.pinned != null && a.unlockedAt)
    .sort((a, b) => a.pinned! - b.pinned!)
    .map((a) => a.id)

/** The (up to) 5 on the player page: pins in order, then the latest unlocked. */
export function showcase(list: readonly Achievement[]): Achievement[] {
  const pins = pinnedIds(list)
  const byId = new Map(list.map((a) => [a.id, a]))
  const rest = list.filter((a) => a.unlockedAt && !pins.includes(a.id)).sort(byUnlocked)
  return [...pins.map((id) => byId.get(id)!), ...rest].slice(0, MAX_PINS)
}

export type StatusFilter = 'all' | 'unlocked' | 'locked'

/** The full list: unlocked first (latest first), then locked by how close they are. */
export function filterAchievements(list: readonly Achievement[], status: StatusFilter, rarity: Rarity | 'all'): Achievement[] {
  const shown = list.filter((a) => rarity === 'all' || a.rarity === rarity)
  const unlocked = status === 'locked' ? [] : shown.filter((a) => a.unlockedAt).sort(byUnlocked)
  const locked = status === 'unlocked' ? [] : shown.filter((a) => !a.unlockedAt).sort(byCloseness)
  return [...unlocked, ...locked]
}

/** The challenges a player is nearest to finishing (never ones given by hand). */
export function closestChallenges(list: readonly Achievement[], count = 3): Achievement[] {
  return list
    .filter((a) => !a.unlockedAt && a.active && a.metric !== 'manual')
    .sort(byCloseness)
    .slice(0, count)
}

export const unlockedCount = (list: readonly Achievement[]) => list.filter((a) => a.unlockedAt).length

/** The list with `id` moved one place up (-1) or down (1); unchanged at either end. */
export function movePin(ids: readonly string[], id: string, by: -1 | 1): string[] {
  const from = ids.indexOf(id)
  const to = from + by
  if (from < 0 || to < 0 || to >= ids.length) return [...ids]
  const next = [...ids]
  next.splice(to, 0, ...next.splice(from, 1))
  return next
}

const count = (n: number) => n.toLocaleString('en-US')
/** "240 / 750 XP", or the total at the top level. */
export const levelLine = (l: LevelInfo) => (l.needs == null ? `${count(l.xp)} XP · Max level` : `${count(l.into)} / ${count(l.needs)} XP`)
export const levelRatio = (l: LevelInfo) => (l.needs ? Math.min(1, l.into / l.needs) : 1)
