import type { MatchCardData, MatchTeam } from '@/composables/useMatches'
import { SLOTS, slotDef } from './bracket'
import { seriesScore } from './reporting'

/** What the season page's Overview and header work out from the season's matches. */

const isSettled = (m: MatchCardData) => m.status === 'confirmed' || m.status === 'forfeit'
const slotOrder = (m: MatchCardData) => SLOTS.findIndex((d) => d.slot === m.bracketSlot)

/** The bracket's matches in slot order (older bracket formats have no slots here and are left out). */
const bracketMatches = (matches: readonly MatchCardData[]) =>
  matches.filter((m) => m.status !== 'cancelled' && slotOrder(m) >= 0).sort((a, b) => slotOrder(a) - slotOrder(b))

export interface SeasonChampion {
  team: MatchTeam
  divisionId: string | null
}

/** Each final's winner (one per division); empty until every bracket is decided. */
export function seasonChampions(matches: readonly MatchCardData[]): SeasonChampion[] {
  const bracket = bracketMatches(matches)
  const won = bracket.flatMap((m) =>
    m.bracketSlot === 'F' && isSettled(m) && m.winnerTeamId ? [{ team: m.winnerTeamId === m.home.id ? m.home : m.away, divisionId: m.divisionId }] : [],
  )
  return won.length === new Set(bracket.map((m) => m.divisionId)).size ? won : []
}

/** Playoff seeds by team id, read from the quarterfinals. */
export function playoffSeeds(matches: readonly MatchCardData[]): Map<string, number> {
  const seeds = new Map<string, number>()
  for (const m of bracketMatches(matches)) {
    const def = slotDef(m.bracketSlot)
    if (def?.round !== 1) continue
    seeds.set(m.home.id, Number(def.home.slice(5)))
    seeds.set(m.away.id, Number(def.away.slice(5)))
  }
  // Fewer than 8 teams: a semifinal side with no quarterfinal had a bye, so it's that slot's top seed.
  const bracket = bracketMatches(matches)
  for (const m of bracket) {
    const def = slotDef(m.bracketSlot)
    if (def?.round !== 2) continue
    for (const [team, src] of [[m.home, def.home], [m.away, def.away]] as const) {
      const feeder = src.slice('W:'.length)
      if (!bracket.some((x) => x.bracketSlot === feeder && x.divisionId === m.divisionId)) seeds.set(team.id, Number(slotDef(feeder)!.home.slice(5)))
    }
  }
  return seeds
}

export interface FeaturedMatches {
  title: string
  /** The tab with the rest of them. */
  tab: 'bracket' | 'matches'
  matches: MatchCardData[]
}

/**
 * The matches worth showing first: the playoff round being played (the final and semifinals once
 * it's decided), else what's next on the schedule (live, then by time, then no time yet), else the
 * latest results. Null before there's a schedule.
 */
export function featuredMatches(matches: readonly MatchCardData[], limit = 4): FeaturedMatches | null {
  const bracket = bracketMatches(matches)
  if (bracket.length) {
    if (seasonChampions(matches).length) {
      return { title: 'How it was won', tab: 'bracket', matches: bracket.filter((m) => slotDef(m.bracketSlot)!.round > 1).sort((a, b) => slotDef(b.bracketSlot)!.round - slotDef(a.bracketSlot)!.round) }
    }
    const inRound = (r: number) => bracket.filter((m) => slotDef(m.bracketSlot)?.round === r)
    const round = [1, 2, 3].find((r) => inRound(r).some((m) => !isSettled(m))) ?? slotDef(bracket[bracket.length - 1]!.bracketSlot)!.round
    return { title: ['Quarterfinals', 'Semifinals', 'The final'][round - 1]!, tab: 'bracket', matches: inRound(round) }
  }
  const order = (m: MatchCardData) => (m.broadcastLive ? 0 : m.timeTbd ? 2 : 1)
  const open = matches
    .filter((m) => !isSettled(m) && m.status !== 'cancelled')
    .sort((a, b) => order(a) - order(b) || a.scheduledAt.localeCompare(b.scheduledAt))
  if (open.length) return { title: 'Next matches', tab: 'matches', matches: open.slice(0, limit) }
  const done = matches.filter(isSettled).sort((a, b) => b.scheduledAt.localeCompare(a.scheduledAt))
  return done.length ? { title: 'Latest results', tab: 'matches', matches: done.slice(0, limit) } : null
}

/** Season totals for the header. Forfeits have a result but no maps; preseason and not-counted matches are left out. */
export function seasonTotals(matches: readonly MatchCardData[]) {
  const counted = matches.filter((m) => m.stage !== 'preseason' && m.counted && m.status !== 'cancelled')
  const played = counted.filter((m) => m.status === 'confirmed')
  const loserMaps = (m: MatchCardData) => Math.min(seriesScore(m, 'home'), seriesScore(m, 'away'))
  return {
    settled: counted.filter(isSettled).length,
    maps: played.reduce((n, m) => n + seriesScore(m, 'home') + seriesScore(m, 'away'), 0),
    /** Series that went to the last possible map (2–1, 3–2, 4–3). */
    distance: played.filter((m) => loserMaps(m) === Math.floor(m.bestOf / 2)).length,
    played: played.length,
  }
}
