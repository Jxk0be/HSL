import { RANK_LABELS, type CodRank } from '@/lib/validation/profile'

/**
 * Division rank ranges (Season 2 plan, step 2). Mirrors `rank_in_range()` / `division_for_rank()` and the
 * `divisions_rank_overlap` trigger in migration `division_rank_ranges`: keep both in step.
 */

/** Enum order, as in Postgres (the old 'crimson' sits just under Crimson 1). */
export const RANK_ORDER: readonly CodRank[] = [
  'bronze',
  'silver',
  'gold',
  'platinum',
  'diamond',
  'crimson',
  'crimson_1',
  'crimson_2',
  'crimson_3',
  'iridescent',
  'top250',
]

/** Ranks a division range can start or end at: the playable ones, never the old Crimson. */
export const RANGE_RANKS: readonly CodRank[] = ['gold', 'platinum', 'diamond', 'crimson_1', 'crimson_2', 'crimson_3', 'iridescent']

export interface RankRange {
  minRank: CodRank | null
  maxRank: CodRank | null
}

export interface RankedDivision extends RankRange {
  id: string
  name: string
  tier: number
}

const pos = (r: CodRank) => RANK_ORDER.indexOf(r)

export const hasRange = (d: RankRange) => d.minRank !== null || d.maxRank !== null

export function rankInRange(rank: CodRank | null | undefined, d: RankRange): boolean {
  if (!rank) return false
  if (!hasRange(d)) return true
  if (rank === 'crimson') return false
  return (d.minRank === null || pos(rank) >= pos(d.minRank)) && (d.maxRank === null || pos(rank) <= pos(d.maxRank))
}

/** The division a rank belongs in: a ranged division wins over one without, then the higher tier. */
export function divisionForRank<D extends RankedDivision>(divisions: readonly D[], rank: CodRank | null | undefined): D | null {
  const fits = divisions.filter((d) => rankInRange(rank, d))
  fits.sort((a, b) => Number(!hasRange(a)) - Number(!hasRange(b)) || a.tier - b.tier || a.name.localeCompare(b.name))
  return fits[0] ?? null
}

/** "Gold – Crimson 1", "Crimson 2 and up", "Up to Diamond", "Any rank". */
export function rangeLabel(d: RankRange): string {
  const { minRank: lo, maxRank: hi } = d
  if (lo && hi) return lo === hi ? RANK_LABELS[lo] : `${RANK_LABELS[lo]} – ${RANK_LABELS[hi]}`
  if (lo) return `${RANK_LABELS[lo]} and up`
  if (hi) return `Up to ${RANK_LABELS[hi]}`
  return 'Any rank'
}

/** Why a new range can't be saved, or null. Same rules as the database. */
export function rangeProblem(range: RankRange, others: readonly (RankRange & { name: string })[]): string | null {
  if (range.minRank === 'crimson' || range.maxRank === 'crimson') return 'Use Crimson 1, 2 or 3.'
  if (range.minRank && range.maxRank && pos(range.minRank) > pos(range.maxRank)) {
    return 'The lowest rank must be at or below the highest.'
  }
  if (!hasRange(range)) return null
  const lo = pos(range.minRank ?? 'bronze')
  const hi = pos(range.maxRank ?? 'top250')
  const clash = others.find((o) => hasRange(o) && lo <= pos(o.maxRank ?? 'top250') && pos(o.minRank ?? 'bronze') <= hi)
  return clash ? `This rank range overlaps ${clash.name}'s. Each rank can belong to only one division.` : null
}

/** True when the rank is above the division's top rank (Top 250 can't play anywhere, so it's left to other checks). */
export function aboveDivision(rank: CodRank | null | undefined, d: RankRange): boolean {
  return !!rank && rank !== 'top250' && d.maxRank !== null && pos(rank) > pos(d.maxRank)
}

export interface DivisionChoice<D extends RankedDivision> {
  division: D
  /** The captain's rank belongs here. */
  fits: boolean
  /** The captain is above this division's top rank, so they can't pick it (the database refuses it too). */
  blocked: boolean
}

/** The divisions a captain can pick when creating a team, with the one their rank belongs in marked. */
export function divisionChoices<D extends RankedDivision>(divisions: readonly D[], rank: CodRank | null | undefined): DivisionChoice<D>[] {
  const home = divisionForRank(divisions, rank)
  return divisions.map((division) => ({ division, fits: home?.id === division.id, blocked: aboveDivision(rank, division) }))
}

export interface PlacementMember {
  name: string
  rank: CodRank | null
  /** A division Staff placed this player in by hand; it wins over the rank. */
  placedDivisionId?: string | null
  /** The team's manager doesn't play, so their rank doesn't count. */
  isManager?: boolean
}

export interface Placement<D extends RankedDivision> {
  /** Where the roster's highest rank belongs. */
  suggested: D | null
  /** Plain-words warnings for the reviewer: players above the team's division, or without a usable rank. */
  warnings: string[]
}

/** Approval queue advice: the division the roster suggests and what doesn't fit the team's current division. */
export function teamPlacement<D extends RankedDivision>(
  divisions: readonly D[],
  divisionId: string | null,
  roster: readonly PlacementMember[],
): Placement<D> {
  const members = roster.filter((m) => !m.isManager)
  const current = divisions.find((d) => d.id === divisionId) ?? null
  const placedIn = (m: PlacementMember) => divisions.find((d) => d.id === m.placedDivisionId) ?? null
  const byRank = members.filter((m) => !placedIn(m))
  const ranked = byRank.filter((m) => m.rank && m.rank !== 'crimson' && m.rank !== 'top250')
  const top = ranked.reduce<CodRank | null>((hi, m) => (hi === null || pos(m.rank!) > pos(hi) ? m.rank : hi), null)
  // The top division anyone on the roster belongs in: by rank, or where Staff placed them.
  const suggested = [top ? divisionForRank(divisions, top) : null, ...members.map(placedIn)]
    .filter((d): d is D => d !== null)
    .reduce<D | null>((best, d) => (best === null || d.tier < best.tier ? d : best), null)
  const warnings: string[] = []
  for (const m of members) {
    const placed = placedIn(m)
    if (placed) {
      if (current && placed.tier < current.tier) warnings.push(`This team should be in ${placed.name}: Staff placed ${m.name} there.`)
    } else if (!m.rank) warnings.push(`${m.name} has no rank on their profile.`)
    else if (m.rank === 'crimson') warnings.push(`${m.name} hasn't chosen a Crimson tier yet.`)
    else if (m.rank === 'top250') warnings.push(`${m.name} is Top 250, who can't play in HSL.`)
    else if (current && aboveDivision(m.rank, current)) {
      const home = divisionForRank(divisions, m.rank)
      warnings.push(
        home
          ? `This team should be in ${home.name}: ${m.name} is ${RANK_LABELS[m.rank]}.`
          : `${m.name} is ${RANK_LABELS[m.rank]}, above ${current.name}.`,
      )
    }
  }
  // Playing up is allowed, but when everyone ranks below the division it's worth a look.
  if (current?.minRank && top && pos(top) < pos(current.minRank) && !members.some((m) => placedIn(m)?.id === current.id)) {
    warnings.push(`Playing up: the highest rank here is ${RANK_LABELS[top]}, and ${current.name} starts at ${RANK_LABELS[current.minRank]}.`)
  }
  if (!current && divisions.length >= 2) warnings.unshift('No division picked yet.')
  return { suggested, warnings }
}

export interface DivisionGroup<T, D extends { id: string; name: string; tier: number }> {
  /** Null = not placed in a division yet. */
  division: D | null
  items: T[]
}

/**
 * Splits a list by division for pages that show divisions again (Season 2 on): top division first, then by tier,
 * unplaced items last. With fewer than 2 divisions it returns one group with no division, so pages look as before.
 */
export function groupByDivision<T, D extends { id: string; name: string; tier: number }>(
  items: readonly T[],
  divisions: readonly D[],
  divisionOf: (item: T) => string | null,
): DivisionGroup<T, D>[] {
  if (divisions.length < 2) return [{ division: null, items: [...items] }]
  const ordered = [...divisions].sort((a, b) => a.tier - b.tier || a.name.localeCompare(b.name))
  const groups: DivisionGroup<T, D>[] = ordered.map((division) => ({
    division,
    items: items.filter((i) => divisionOf(i) === division.id),
  }))
  const known = new Set(ordered.map((d) => d.id))
  const rest = items.filter((i) => {
    const id = divisionOf(i)
    return id === null || !known.has(id)
  })
  if (rest.length) groups.push({ division: null, items: rest })
  return groups.filter((g) => g.items.length > 0)
}
