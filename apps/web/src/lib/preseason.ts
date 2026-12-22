/**
 * Preseason helpers. Preseason matches are real matches with stage 'preseason' and week 0; the
 * rules themselves live in the preseason_* database functions, mirrored here only to warn early.
 */

/** "Week 3" ("Wk 3" short), or "Preseason" ("Pre" short) for week 0. */
export function weekLabel(week: number, short = false): string {
  if (week === 0) return short ? 'Pre' : 'Preseason'
  return short ? `Wk ${week}` : `Week ${week}`
}

/** Hours each match needs to itself (preseason_conflict in the database). */
export const PRESEASON_GAP_HOURS = 2

/** Matches a team plays when `n` teams say yes: a circle, so 2 each (1 when only 2 teams). */
export function preseasonMatchCount(n: number): number {
  if (n < 2) return 0
  return n === 2 ? 1 : n
}

interface PreseasonDivision {
  id: string
  name: string
  tier: number
}

export interface PreseasonGroup<T, D extends PreseasonDivision> {
  /** Null = the whole league (a season without 2+ divisions). */
  division: D | null
  teams: T[]
  matches: number
}

export interface PreseasonPlan<T, D extends PreseasonDivision> {
  /** One circle per division, top division first; divisions without a yes are listed too. */
  groups: PreseasonGroup<T, D>[]
  matches: number
  /** The only team in its division that said yes: it gets no match. */
  alone: { team: T; division: D }[]
  /** Teams with no division yet (2+ divisions only): they block the pairings. */
  unplaced: T[]
  /** Why the pairings can't be made yet, or null. Mirrors preseason_generate. */
  problem: string | null
}

/** What "Make the pairings" would do with the teams that said yes. Teams only play inside their division. */
export function preseasonPlan<T extends { name: string; divisionId: string | null }, D extends PreseasonDivision>(
  yes: readonly T[],
  divisions: readonly D[],
): PreseasonPlan<T, D> {
  const multi = divisions.length >= 2
  const group = (division: D | null, teams: T[]) => ({ division, teams, matches: preseasonMatchCount(teams.length) })
  const groups = multi
    ? [...divisions].sort((a, b) => a.tier - b.tier).map((d) => group(d, yes.filter((t) => t.divisionId === d.id)))
    : [group(null, [...yes])]
  const unplaced = multi ? yes.filter((t) => !divisions.some((d) => d.id === t.divisionId)) : []
  const matches = groups.reduce((n, g) => n + g.matches, 0)
  const alone = groups.flatMap((g) => (g.division && g.teams.length === 1 ? [{ team: g.teams[0]!, division: g.division }] : []))
  let problem: string | null = null
  if (yes.length < 2) problem = 'At least 2 teams need to say yes.'
  else if (unplaced.length) problem = `Not in a division yet: ${unplaced.map((t) => t.name).join(', ')}.`
  else if (matches === 0) problem = 'At least 2 teams in the same division need to say yes.'
  return { groups, matches, alone, unplaced, problem }
}

/**
 * True when a pairing's teams are in different divisions, which only happens when Staff move a team after the
 * pairings are made. Always false without 2+ divisions.
 */
export function crossesDivisions(
  p: { home: { divisionId: string | null }; away: { divisionId: string | null } },
  divisions: readonly PreseasonDivision[],
): boolean {
  return divisions.length >= 2 && p.home.divisionId !== p.away.divisionId
}

/**
 * Why a proposed time would be refused, or null. Mirrors preseason_propose_as: at least 1 hour
 * from now, before the regular season starts, and not within 2 hours of another match.
 */
export function preseasonTimeProblem(
  at: Date,
  opts: { now?: Date; seasonStartsAt?: Date | null; otherMatches?: { scheduledAt: string; label: string }[] } = {},
): string | null {
  const now = opts.now ?? new Date()
  if (at.getTime() < now.getTime() + 60 * 60_000) return 'Pick a time at least 1 hour from now.'
  if (opts.seasonStartsAt && at.getTime() >= opts.seasonStartsAt.getTime()) {
    return 'Preseason matches have to be played before the regular season starts.'
  }
  const gap = PRESEASON_GAP_HOURS * 3600_000
  const clash = (opts.otherMatches ?? []).find((m) => Math.abs(new Date(m.scheduledAt).getTime() - at.getTime()) < gap)
  if (clash) return `Too close to ${clash.label}. Each match needs ${PRESEASON_GAP_HOURS} hours to itself so it can be cast.`
  return null
}
