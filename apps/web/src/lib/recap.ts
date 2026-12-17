import { bestBy, kd, type Breakdown, type NamedLine } from './playerStats'
import { minMapsToRank, rankMap, splitRanked, type LeaderboardRow } from './leaderboard'
import { ordinal } from './ordinal'

/** A season recap's big numbers and highlight cards: what the /recap pages draw. */
export interface RecapTile {
  label: string
  value: string
  /** "3rd of 24" under the number. */
  hint?: string
}
export interface RecapHighlight {
  title: string
  value: string
  detail: string
  /** Where the card links (a match, a map's page…); null for none. */
  to: string | null
  /** Map name for its art behind the card. */
  map?: string
}

export interface PlayerSeasonLine {
  season_id: string
  team_id: string | null
  team_name: string | null
  team_tag: string | null
  maps_played: number
  kills: number
  deaths: number
  map_wins: number
  win_pct: number
}

export interface StandingLine {
  team_id: string
  rank: number
  wins: number
  losses: number
  maps_won: number
  maps_lost: number
}

const fmtKd = (k: number, d: number) => kd(k, d).toFixed(2)
const lineKd = (l: NamedLine) => fmtKd(l.kills, l.deaths)

/** "Champions", "Finished 3rd", or null before anyone has played. */
export function finishText(standing: StandingLine | null | undefined, champion: boolean, running: boolean): string | null {
  if (champion) return 'Champions'
  if (!standing || standing.wins + standing.losses === 0) return null
  return `${running ? 'Sitting' : 'Finished'} ${ordinal(standing.rank)}`
}

/** Where a player ranks in K/D and kills among players with enough maps that season. */
export function playerRanks(rows: readonly LeaderboardRow[], key: string) {
  const { ranked } = splitRanked(rows, minMapsToRank(rows))
  return {
    of: ranked.length,
    kd: rankMap(ranked, 'kd').get(key) ?? null,
    kills: rankMap(ranked, 'kills').get(key) ?? null,
  }
}

export function playerRecap(input: {
  line: PlayerSeasonLine
  breakdown: Breakdown
  ranks: { of: number; kd: number | null; kills: number | null }
  standing: StandingLine | null
  champion: boolean
  running: boolean
  playoff: PlayerSeasonLine | null
}): { tiles: RecapTile[]; highlights: RecapHighlight[] } {
  const { line, breakdown: b, ranks, standing } = input
  const rankHint = (r: number | null) => (r ? `${ordinal(r)} of ${ranks.of}` : undefined)
  const tiles: RecapTile[] = [
    { label: 'K/D', value: fmtKd(line.kills, line.deaths), hint: rankHint(ranks.kd) },
    { label: 'Kills', value: String(line.kills), hint: rankHint(ranks.kills) },
    { label: 'Maps', value: String(line.maps_played) },
    { label: 'Map win %', value: `${Math.round(Number(line.win_pct))}%`, hint: `${line.map_wins} won` },
  ]
  if (b.career.matches) tiles.push({ label: 'Series', value: `${b.career.wins}–${b.career.losses}` })
  if (b.career.mvps) tiles.push({ label: 'MVPs', value: String(b.career.mvps), hint: 'best K/D in the match' })

  const highlights: RecapHighlight[] = []
  const best = b.best_match
  if (best) {
    highlights.push({
      title: 'Best match',
      value: fmtKd(best.kills, best.deaths),
      detail: `${best.kills}–${best.deaths} over ${best.maps} ${best.maps === 1 ? 'map' : 'maps'}${best.opponent ? ` vs ${best.opponent}` : ''}${best.won ? ', a win' : best.won === false ? ', a loss' : ''}`,
      to: `/matches/${best.match_id}`,
    })
  }
  const fav = [...b.maps].sort((x, y) => y.maps - x.maps || y.wins - x.wins || x.name.localeCompare(y.name))[0]
  if (fav) {
    highlights.push({ title: 'Most played map', value: fav.name, detail: `${fav.maps} maps, ${fav.wins} won, ${lineKd(fav)} K/D`, to: null, map: fav.name })
  }
  const bestMap = bestBy(b.maps)
  if (bestMap && bestMap.name !== fav?.name) {
    highlights.push({ title: 'Best map', value: bestMap.name, detail: `${lineKd(bestMap)} K/D over ${bestMap.maps} maps`, to: null, map: bestMap.name })
  }
  const bestMode = bestBy(b.modes)
  if (bestMode) highlights.push({ title: 'Best mode', value: bestMode.name, detail: `${lineKd(bestMode)} K/D over ${bestMode.maps} maps`, to: null })

  const finish = finishText(standing, input.champion, input.running)
  if (finish && line.team_id) {
    highlights.push({
      title: input.champion ? 'Season champion' : 'Team',
      value: finish,
      detail: `${line.team_name ?? 'Their team'}${standing ? `, ${standing.wins}–${standing.losses} in the regular season` : ''}`,
      to: `/teams/${line.team_id}`,
    })
  }
  if (input.playoff && input.playoff.maps_played > 0) {
    const p = input.playoff
    highlights.push({ title: 'Playoffs', value: `${fmtKd(p.kills, p.deaths)} K/D`, detail: `${p.kills}–${p.deaths} over ${p.maps_played} playoff maps`, to: null })
  }
  return { tiles, highlights }
}

export interface TeamRecapPlayer {
  key: string
  userId: string | null
  name: string
  avatarUrl: string | null
  maps: number
  kills: number
  deaths: number
}

export function teamRecap(input: {
  standing: (StandingLine & { last5: string[] }) | null
  teams: number
  champion: boolean
  running: boolean
  players: TeamRecapPlayer[]
  maps: { name: string; mode: string; wins: number; losses: number }[]
}): { tiles: RecapTile[]; highlights: RecapHighlight[] } {
  const s = input.standing
  const tiles: RecapTile[] = []
  const finish = finishText(s, input.champion, input.running)
  if (finish) tiles.push({ label: 'Finish', value: input.champion ? '1st' : ordinal(s!.rank), hint: input.champion ? 'Champions' : `of ${input.teams}` })
  if (s) {
    tiles.push({ label: 'Series', value: `${s.wins}–${s.losses}` })
    tiles.push({ label: 'Maps', value: `${s.maps_won}–${s.maps_lost}` })
    const diff = s.maps_won - s.maps_lost
    tiles.push({ label: 'Map diff', value: diff > 0 ? `+${diff}` : String(diff) })
  }
  const kills = input.players.reduce((n, p) => n + p.kills, 0)
  const deaths = input.players.reduce((n, p) => n + p.deaths, 0)
  if (kills + deaths) tiles.push({ label: 'Team K/D', value: fmtKd(kills, deaths) })

  const highlights: RecapHighlight[] = []
  const most = Math.max(0, ...input.players.map((p) => p.maps))
  const bar = Math.min(5, Math.ceil(most / 2))
  const top = [...input.players].filter((p) => p.maps >= bar).sort((a, b) => kd(b.kills, b.deaths) - kd(a.kills, a.deaths) || b.kills - a.kills)[0]
  if (top) {
    highlights.push({ title: 'Top fragger', value: top.name, detail: `${fmtKd(top.kills, top.deaths)} K/D over ${top.maps} maps`, to: top.userId ? `/players/${top.userId}` : null })
  }
  const killer = [...input.players].sort((a, b) => b.kills - a.kills)[0]
  if (killer && killer.key !== top?.key && killer.kills > 0) {
    highlights.push({ title: 'Most kills', value: killer.name, detail: `${killer.kills} kills over ${killer.maps} maps`, to: killer.userId ? `/players/${killer.userId}` : null })
  }
  const played = input.maps.filter((m) => m.wins + m.losses > 0)
  const bestMap = [...played].sort((a, b) => b.wins - a.wins || a.losses - b.losses || a.name.localeCompare(b.name))[0]
  if (bestMap && bestMap.wins > 0) highlights.push({ title: 'Best map', value: bestMap.name, detail: `${bestMap.mode}: ${bestMap.wins}–${bestMap.losses}`, to: null, map: bestMap.name })
  const worst = [...played].sort((a, b) => b.losses - a.losses || a.wins - b.wins || a.name.localeCompare(b.name))[0]
  if (worst && worst.losses >= 2 && worst.losses > worst.wins && worst.name !== bestMap?.name) {
    highlights.push({ title: 'Toughest map', value: worst.name, detail: `${worst.mode}: ${worst.wins}–${worst.losses}`, to: null, map: worst.name })
  }
  return { tiles, highlights }
}
