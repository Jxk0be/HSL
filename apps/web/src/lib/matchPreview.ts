import { ordinal } from './ordinal'
import { buildScoutReport, topPlayers, type ScoutMatch, type ScoutMeeting, type WinLoss } from './scoutReport'

/** One team's line in the standings, as the preview needs it. */
export interface PreviewStanding {
  rank: number
  wins: number
  losses: number
  winPct: number
  mapDiff: number
  /** Newest first, "W" / "L". */
  last5: string[]
}

export interface PreviewPlayer {
  key: string
  userId: string | null
  name: string
  avatarUrl: string | null
  maps: number
  kd: number
}

export interface PreviewModeRow {
  id: string
  name: string
  home: WinLoss
  away: WinLoss
}

export interface MatchPreview {
  home: { standing: PreviewStanding | null; players: PreviewPlayer[] }
  away: { standing: PreviewStanding | null; players: PreviewPlayer[] }
  /** Map wins and losses per mode for both teams, in series order. */
  modes: PreviewModeRow[]
  /** The last time they met, from the home team's side. */
  lastMeeting: ScoutMeeting | null
  /** Short talking points, the most telling first. */
  facts: string[]
}

export const PREVIEW_PLAYERS = 3

/** "W3" for three wins in a row, "L2"…; null with no results. `last5` is newest first. */
export function streak(last5: readonly string[]): { kind: 'W' | 'L'; count: number } | null {
  const first = last5[0]
  if (first !== 'W' && first !== 'L') return null
  let count = 0
  for (const r of last5) {
    if (r !== first) break
    count++
  }
  return { kind: first, count }
}

const plural = (n: number, one: string, many = `${one}s`) => `${n} ${n === 1 ? one : many}`

/**
 * Talking points for a match preview. Only facts that are clearly true and worth saying: a streak of
 * 3+, a meeting earlier in the season, a gap in the standings, a mode one side has dominated.
 */
export function previewFacts(
  teams: { home: { tag: string; standing: PreviewStanding | null }; away: { tag: string; standing: PreviewStanding | null } },
  modes: PreviewModeRow[],
  lastMeeting: ScoutMeeting | null,
): string[] {
  const facts: string[] = []
  const { home, away } = teams

  if (lastMeeting) {
    const winner = lastMeeting.won ? home.tag : away.tag
    const hi = Math.max(lastMeeting.score, lastMeeting.opponentScore)
    const lo = Math.min(lastMeeting.score, lastMeeting.opponentScore)
    facts.push(`Rematch: ${winner} won their last meeting ${hi}–${lo}.`)
  } else if (home.standing?.wins || home.standing?.losses || away.standing?.wins || away.standing?.losses) {
    facts.push('First meeting between these two teams.')
  }

  for (const t of [home, away]) {
    const s = t.standing && streak(t.standing.last5)
    if (s && s.count >= 3) facts.push(`${t.tag} ${s.kind === 'W' ? 'have won' : 'have lost'} ${s.count} in a row.`)
  }

  if (home.standing && away.standing && home.standing.wins + home.standing.losses > 0 && away.standing.wins + away.standing.losses > 0) {
    const gap = Math.abs(home.standing.rank - away.standing.rank)
    if (gap >= 4) {
      const [hi, lo] = home.standing.rank < away.standing.rank ? [home, away] : [away, home]
      facts.push(`${hi.tag} sit ${gap} places above ${lo.tag} in the standings.`)
    } else if (gap <= 1 && home.standing.rank !== away.standing.rank) {
      facts.push(`Neighbors in the standings: ${home.tag} ${ordinal(home.standing.rank)}, ${away.tag} ${ordinal(away.standing.rank)}.`)
    }
  }

  for (const m of modes) {
    for (const [a, b, ra, rb] of [[home.tag, away.tag, m.home, m.away], [away.tag, home.tag, m.away, m.home]] as const) {
      if (ra.wins >= 3 && ra.losses === 0 && rb.losses >= 1) {
        facts.push(`${a} are unbeaten in ${m.name} (${plural(ra.wins, 'map')}); ${b} are ${rb.wins}–${rb.losses}.`)
      }
    }
  }
  return facts.slice(0, 4)
}

interface StatLine {
  player_key: string
  user_id: string | null
  name: string
  avatar_url: string | null
  maps_played: number
  kd: number
  kills: number
}

/** Puts the preview together from both teams' settled matches, standings rows and player stats. */
export function buildMatchPreview(input: {
  home: { id: string; tag: string }
  away: { id: string; tag: string }
  matches: ScoutMatch[]
  standings: Record<string, PreviewStanding | undefined>
  stats: { home: StatLine[]; away: StatLine[] }
  roster: ReadonlySet<string>
}): MatchPreview {
  const { home, away } = input
  // mine = home, theirs = away.
  const report = buildScoutReport(input.matches, home.id, away.id)
  const modes = report.modes.map((m) => ({ id: m.id, name: m.name, home: m.mine, away: m.theirs }))
  const players = (rows: StatLine[]): PreviewPlayer[] =>
    topPlayers(rows, input.roster)
      .slice(0, PREVIEW_PLAYERS)
      .map((p) => ({ key: p.player_key, userId: p.user_id, name: p.name, avatarUrl: p.avatar_url, maps: p.maps_played, kd: p.kd }))
  const hs = input.standings[home.id] ?? null
  const as = input.standings[away.id] ?? null
  return {
    home: { standing: hs, players: players(input.stats.home) },
    away: { standing: as, players: players(input.stats.away) },
    modes,
    lastMeeting: report.lastMeeting,
    facts: previewFacts({ home: { tag: home.tag, standing: hs }, away: { tag: away.tag, standing: as } }, modes, report.lastMeeting),
  }
}
