/**
 * The goals an achievement can have, in plain words (Control center → Achievements). Keep the list and
 * the mode / season flags in step with the check constraints on public.achievements; the database
 * refuses anything else.
 */
export const GOALS = [
  { metric: 'maps_played', label: 'League maps played', mode: true, season: true },
  { metric: 'map_wins', label: 'League maps won', mode: true, season: true },
  { metric: 'match_wins', label: 'League matches won', mode: false, season: true },
  { metric: 'match_win_streak', label: 'League matches won in a row', mode: false, season: true },
  { metric: 'sweeps', label: 'Matches won without losing a map', mode: false, season: true },
  { metric: 'kills', label: 'Total league kills', mode: true, season: true },
  { metric: 'kills_in_map', label: 'Kills in one map', mode: true, season: true },
  { metric: 'kd_in_map', label: 'K/D in one map (10+ kills)', mode: true, season: true },
  { metric: 'mvps', label: 'Match MVPs', mode: false, season: true },
  { metric: 'seasons_played', label: 'Seasons played', mode: false, season: false },
  { metric: 'championships', label: 'Seasons won', mode: false, season: true },
  { metric: 'eights_games', label: '8s games played', mode: false, season: false },
  { metric: 'eights_wins', label: '8s games won', mode: false, season: false },
  { metric: 'eights_win_streak', label: '8s games won in a row', mode: false, season: false },
  { metric: 'eights_peak_elo', label: 'Highest 8s Elo', mode: false, season: false },
  { metric: 'matches_cast', label: 'League matches cast', mode: false, season: true },
  { metric: 'stat_sheets', label: 'Stat sheets entered', mode: false, season: true },
  { metric: 'manual', label: 'Given by hand by Staff', mode: false, season: false },
] as const

export type Metric = (typeof GOALS)[number]['metric']

/** An unknown metric (one added to the database first) still shows, by its key. */
export const goalOf = (metric: string) =>
  GOALS.find((g) => g.metric === metric) ?? { metric, label: metric, mode: false, season: false }

const MAX_TARGET = 1_000_000
/** The typed target as a number, or what's wrong with it. K/D takes two decimals, the rest whole numbers. */
export function parseTarget(metric: string, raw: string): { value: number } | { problem: string } {
  const text = raw.trim().replaceAll(',', '')
  const kd = metric === 'kd_in_map'
  if (!(kd ? /^\d+(\.\d{1,2})?$/ : /^\d+$/).test(text)) return { problem: kd ? 'Use a number like 2 or 1.75.' : 'Use a whole number.' }
  const value = Number(text)
  if (value <= 0) return { problem: 'Use a number above 0.' }
  if (value > MAX_TARGET) return { problem: 'Use 1,000,000 or less.' }
  return { value }
}

/** 1200 → "1,200"; a K/D always has a decimal: 2 → "2.0". */
export const formatTarget = (metric: string, n: number) =>
  n.toLocaleString('en-US', metric === 'kd_in_map' ? { minimumFractionDigits: 1, maximumFractionDigits: 2 } : {})

const an = (noun: string) => `${/^([aeiou]|HSL|S&D)/i.test(noun) ? 'an' : 'a'} ${noun}`

/** A challenge text for the goal, such as "30 kills in one Hardpoint map"; empty for by-hand ones. */
export function suggestDescription(metric: string, target: number, modeName: string | null, seasonName: string | null): string {
  const n = formatTarget(metric, target)
  const one = target === 1
  /** "a league map" or "25 league maps" */
  const some = (singular: string, plural: string) => (one ? an(singular) : `${n} ${plural}`)
  const kind = modeName ?? 'league'
  const text = (): string => {
    switch (metric as Metric) {
      case 'maps_played':
        return `Play ${some(`${kind} map`, `${kind} maps`)}`
      case 'map_wins':
        return `Win ${some(`${kind} map`, `${kind} maps`)}`
      case 'match_wins':
        return `Win ${some('league match', 'league matches')}`
      case 'match_win_streak':
        return `Win ${some('league match', 'league matches in a row')}`
      case 'sweeps':
        return `Win ${some('match', 'matches')} without losing a map`
      case 'kills':
        return `${n} ${kind} ${one ? 'kill' : 'kills'}`
      case 'kills_in_map':
        return `${n} ${one ? 'kill' : 'kills'} in one ${modeName ? `${modeName} ` : ''}map`
      case 'kd_in_map':
        return `${n} K/D or better in one ${modeName ? `${modeName} ` : ''}map (10+ kills)`
      case 'mvps':
        return one ? 'Be the match MVP' : `Be the match MVP ${n} times`
      case 'seasons_played':
        return `Play in ${some('HSL season', 'HSL seasons')}`
      case 'championships':
        return seasonName && one ? `Win ${seasonName}` : `Win ${one ? 'an HSL season' : `${n} HSL seasons`}`
      case 'eights_games':
        return `Play ${one ? 'an 8s game' : `${n} 8s games`}`
      case 'eights_wins':
        return `Win ${one ? 'an 8s game' : `${n} 8s games`}`
      case 'eights_win_streak':
        return `Win ${one ? 'an 8s game' : `${n} 8s games in a row`}`
      case 'eights_peak_elo':
        return `Reach ${n} Elo in 8s`
      case 'matches_cast':
        return `Cast ${some('league match', 'league matches')}`
      case 'stat_sheets':
        return `Enter the player stats for ${some('league match', 'league matches')}`
      default:
        return ''
    }
  }
  const words = text()
  return words && seasonName && metric !== 'championships' ? `${words} in ${seasonName}` : words
}

/** The goal exactly as saved, for lists: "Kills in one map: 30 · Hardpoint · Season 1". */
export function goalLine(metric: string, target: number, modeName: string | null, seasonName: string | null): string {
  const label = goalOf(metric).label
  return [metric === 'manual' ? label : `${label}: ${formatTarget(metric, target)}`, modeName, seasonName].filter(Boolean).join(' · ')
}
