/**
 * Standings from a season's confirmed results, with the rulebook's tiebreaks (rule 5.5):
 *   1. series win %  2. map differential  3. head-to-head among the tied teams
 *   4. round differential on deciding maps  5. admin decision (flagged, then by name)
 * "Deciding map" = the last map of each series (the map that settled it).
 */

import { winsNeeded } from './reporting'

export interface ResultMap {
  number: number
  homeScore: number
  awayScore: number
}

export interface Result {
  homeTeamId: string
  awayTeamId: string
  winnerTeamId: string | null
  maps: ResultMap[]
  /** Map wins a forfeit counts for: 2 in a best of 3 (the default), 3 in a best of 5. */
  bestOf?: number
  /** The team that forfeited: a clean-sweep loss for it (as in the database's match_results_v). */
  forfeitTeamId?: string | null
  /** Both teams forfeited: a clean-sweep loss for each. */
  doubleForfeit?: boolean
}

export interface StandingRow {
  teamId: string
  name: string
  played: number
  wins: number
  losses: number
  /** Series win %, 0–100 with one decimal (0 with no matches). Mirrors division_standings.win_pct. */
  winPct: number
  mapsWon: number
  mapsLost: number
  mapDiff: number
  decidingRoundDiff: number
  /** Still tied after every rule: an admin must decide the order. */
  needsAdminDecision: boolean
}

export function computeStandings(teams: { id: string; name: string }[], results: Result[]): StandingRow[] {
  const rows = new Map<string, StandingRow>(
    teams.map((t) => [
      t.id,
      {
        teamId: t.id,
        name: t.name,
        played: 0,
        wins: 0,
        losses: 0,
        winPct: 0,
        mapsWon: 0,
        mapsLost: 0,
        mapDiff: 0,
        decidingRoundDiff: 0,
        needsAdminDecision: false,
      },
    ]),
  )

  for (const r of results) {
    const home = rows.get(r.homeTeamId)
    const away = rows.get(r.awayTeamId)
    if (!home || !away) continue
    if (r.doubleForfeit) {
      for (const t of [home, away]) {
        t.played++
        t.losses++
        t.mapsLost += winsNeeded(r.bestOf)
      }
      continue
    }
    if (!r.winnerTeamId) continue
    home.played++
    away.played++
    if (r.winnerTeamId === r.homeTeamId) {
      home.wins++
      away.losses++
    } else {
      away.wins++
      home.losses++
    }
    if (r.forfeitTeamId) {
      const [winner, loser] = r.forfeitTeamId === r.homeTeamId ? [away, home] : [home, away]
      winner.mapsWon += winsNeeded(r.bestOf)
      loser.mapsLost += winsNeeded(r.bestOf)
      continue
    }
    for (const m of r.maps) {
      if (m.homeScore > m.awayScore) {
        home.mapsWon++
        away.mapsLost++
      } else if (m.awayScore > m.homeScore) {
        away.mapsWon++
        home.mapsLost++
      }
    }
    const deciding = [...r.maps].sort((a, b) => b.number - a.number)[0]
    if (deciding) {
      home.decidingRoundDiff += deciding.homeScore - deciding.awayScore
      away.decidingRoundDiff += deciding.awayScore - deciding.homeScore
    }
  }
  for (const row of rows.values()) {
    row.mapDiff = row.mapsWon - row.mapsLost
    row.winPct = row.played ? Math.round((row.wins * 1000) / row.played) / 10 : 0
  }

  // Head-to-head series wins within a group of tied teams.
  const h2h = (group: StandingRow[]) => {
    const ids = new Set(group.map((g) => g.teamId))
    const wins = new Map(group.map((g) => [g.teamId, 0]))
    for (const r of results) {
      if (r.winnerTeamId && ids.has(r.homeTeamId) && ids.has(r.awayTeamId)) {
        wins.set(r.winnerTeamId, (wins.get(r.winnerTeamId) ?? 0) + 1)
      }
    }
    return wins
  }

  const byPrimary = (a: StandingRow, b: StandingRow) => b.winPct - a.winPct || b.mapDiff - a.mapDiff
  const sorted = [...rows.values()].sort(byPrimary)

  // Resolve groups tied on win % and map differential.
  const out: StandingRow[] = []
  for (let i = 0; i < sorted.length; ) {
    let j = i + 1
    while (j < sorted.length && byPrimary(sorted[i]!, sorted[j]!) === 0) j++
    const group = sorted.slice(i, j)
    if (group.length > 1) {
      const wins = h2h(group)
      group.sort(
        (a, b) =>
          (wins.get(b.teamId) ?? 0) - (wins.get(a.teamId) ?? 0) ||
          b.decidingRoundDiff - a.decidingRoundDiff ||
          b.wins - a.wins ||
          a.name.localeCompare(b.name),
      )
      for (let k = 0; k < group.length; k++) {
        const prev = group[k - 1]
        const next = group[k + 1]
        const same = (x?: StandingRow) =>
          x &&
          (wins.get(x.teamId) ?? 0) === (wins.get(group[k]!.teamId) ?? 0) &&
          x.decidingRoundDiff === group[k]!.decidingRoundDiff
        if (same(prev) || same(next)) group[k]!.needsAdminDecision = true
      }
    }
    out.push(...group)
    i = j
  }
  return out
}
