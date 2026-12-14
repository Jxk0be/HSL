import { ALWAYS_RANKED_MAPS } from './leaderboard'
import { seriesScore } from './reporting'
import { teamOutcome } from './matchOutcome'

export interface ScoutTeam {
  id: string
  tag: string
  name: string
}

export interface ScoutMap {
  number: number
  modeId: string
  mode: string
  /** The mode's place in a series (Hardpoint first); null when it has none. */
  modeSlot: number | null
  mapId: string
  map: string
  /** Admin-uploaded map art; bundled art is the fallback (lib/mapArt). */
  mapImageUrl: string | null
  homeScore: number | null
  awayScore: number | null
  winnerTeamId: string | null
}

/** A settled match that counts (confirmed or forfeited, not preseason). */
export interface ScoutMatch {
  id: string
  status: string
  scheduledAt: string
  home: ScoutTeam
  away: ScoutTeam
  homeSeries: number | null
  awaySeries: number | null
  winnerTeamId: string | null
  forfeitTeamId: string | null
  doubleForfeit: boolean
  bestOf: number
  maps: ScoutMap[]
}

export interface WinLoss {
  wins: number
  losses: number
}
export type MapAdvice = 'play' | 'avoid'
export interface ScoutMapRecord {
  id: string
  name: string
  theirs: WinLoss
  mine: WinLoss
}
export interface ScoutMode extends ScoutMapRecord {
  /** Maps either team has played in this mode, the opponent's most played first. */
  maps: (ScoutMapRecord & {
    imageUrl: string | null
    /** False when only the viewer's team has played it. */
    scouted: boolean
    /** Whether the records clearly say to play or avoid it; null for anything less than clear. */
    advice: MapAdvice | null
  })[]
}

/** A match from one team's side. */
export interface ScoutResult {
  id: string
  scheduledAt: string
  won: boolean
  /** "Win", "Loss · Forfeit" … */
  label: string
  opponent: ScoutTeam
  score: number
  opponentScore: number
}
export interface ScoutMeeting extends ScoutResult {
  maps: { number: number; mode: string; map: string; imageUrl: string | null; score: number | null; opponentScore: number | null; won: boolean }[]
}

export interface ScoutReport {
  /** Modes in series order. */
  modes: ScoutMode[]
  /** The opponent's last results, newest first. */
  recent: ScoutResult[]
  /** The last time the two teams met, from the viewer's side. */
  lastMeeting: ScoutMeeting | null
}

export const RECENT_RESULTS = 5

const played = (r: WinLoss) => r.wins + r.losses

/** "2–1", or a dash when they haven't played it. */
export const formatRecord = (r: WinLoss): string => (played(r) ? `${r.wins}–${r.losses}` : '–')

/** Good on a map: 2+ wins and at least two thirds of the games. Bad is the mirror image. */
const strong = (r: WinLoss) => r.wins >= 2 && r.wins * 3 >= played(r) * 2
const weak = (r: WinLoss) => r.losses >= 2 && r.losses * 3 >= played(r) * 2

/**
 * "Play this" when the viewer's team is good on a map and the opponent is bad on it, "avoid this" the
 * other way around. Both teams need 2+ games there, so one lucky map or a map nobody has tried never
 * turns into advice.
 */
export function mapAdvice(mine: WinLoss, theirs: WinLoss): MapAdvice | null {
  if (strong(mine) && weak(theirs)) return 'play'
  if (strong(theirs) && weak(mine)) return 'avoid'
  return null
}

function resultFor(m: ScoutMatch, teamId: string): ScoutResult | null {
  const outcome = teamOutcome(m, teamId)
  if (!outcome) return null
  const side = m.home.id === teamId ? 'home' : 'away'
  const other = side === 'home' ? 'away' : 'home'
  return { id: m.id, scheduledAt: m.scheduledAt, ...outcome, opponent: m[other], score: seriesScore(m, side), opponentScore: seriesScore(m, other) }
}

/** What a team should know about its next opponent, from both teams' settled matches. */
export function buildScoutReport(matches: ScoutMatch[], mine: string, theirs: string): ScoutReport {
  const newest = [...matches].sort((a, b) => Date.parse(b.scheduledAt) - Date.parse(a.scheduledAt))
  const modes = new Map<string, ScoutMode & { slot: number }>()
  const blank = (id: string, name: string): ScoutMapRecord => ({ id, name, theirs: { wins: 0, losses: 0 }, mine: { wins: 0, losses: 0 } })

  for (const m of newest) {
    // A forfeit has no maps that were really played.
    if (m.status !== 'confirmed') continue
    for (const x of m.maps) {
      if (!x.winnerTeamId) continue
      for (const side of ['home', 'away'] as const) {
        const team = m[side].id
        const who = team === theirs ? 'theirs' : team === mine ? 'mine' : null
        if (!who) continue
        let mode = modes.get(x.modeId)
        if (!mode) modes.set(x.modeId, (mode = { ...blank(x.modeId, x.mode), slot: x.modeSlot ?? 99, maps: [] }))
        let map = mode.maps.find((r) => r.id === x.mapId)
        if (!map) mode.maps.push((map = { ...blank(x.mapId, x.map), imageUrl: x.mapImageUrl, scouted: false, advice: null }))
        const key = x.winnerTeamId === team ? 'wins' : 'losses'
        mode[who][key]++
        map[who][key]++
        if (who === 'theirs') map.scouted = true
      }
    }
  }

  const meeting = newest.find((m) => [m.home.id, m.away.id].includes(mine) && [m.home.id, m.away.id].includes(theirs))
  const meetingResult = meeting ? resultFor(meeting, mine) : null
  const atHome = meeting?.home.id === mine
  return {
    modes: [...modes.values()]
      .sort((a, b) => a.slot - b.slot || a.name.localeCompare(b.name))
      .map(({ slot: _slot, ...mode }) => ({
        ...mode,
        maps: mode.maps.map((r) => ({ ...r, advice: mapAdvice(r.mine, r.theirs) })).sort((a, b) => played(b.theirs) - played(a.theirs) || played(b.mine) - played(a.mine) || a.name.localeCompare(b.name)),
      })),
    recent: newest.flatMap((m) => resultFor(m, theirs) ?? []).slice(0, RECENT_RESULTS),
    lastMeeting:
      meeting && meetingResult
        ? {
            ...meetingResult,
            maps: (meeting.status === 'confirmed' ? [...meeting.maps] : [])
              .sort((a, b) => a.number - b.number)
              .map((x) => ({
                number: x.number,
                mode: x.mode,
                map: x.map,
                imageUrl: x.mapImageUrl,
                score: atHome ? x.homeScore : x.awayScore,
                opponentScore: atHome ? x.awayScore : x.homeScore,
                won: x.winnerTeamId === mine,
              })),
          }
        : null,
  }
}

/** The maps a team has won most often, across modes; fewer losses break ties. */
export function topMaps(modes: ScoutMode[], limit = 3) {
  return modes
    .flatMap((mode) => mode.maps.map((m) => ({ id: `${mode.id}:${m.id}`, name: m.name, imageUrl: m.imageUrl, mode: mode.name, record: m.theirs })))
    .filter((m) => m.record.wins > 0)
    .sort((a, b) => b.record.wins - a.record.wins || a.record.losses - b.record.losses || a.name.localeCompare(b.name))
    .slice(0, limit)
}

export const TOP_PLAYERS = 5

/**
 * The opponent's best players by K/D. Players who left the team are skipped, and so is anyone with
 * few maps next to the rest (half the most played, at most 5: the leaderboard's bar), so one hot map
 * doesn't top the list. Players without an account yet can't be checked against the roster and stay.
 */
export function topPlayers<T extends { user_id: string | null; maps_played: number; kd: number; kills: number }>(players: T[], roster: ReadonlySet<string>): T[] {
  const current = players.filter((p) => !p.user_id || roster.has(p.user_id))
  const min = Math.min(ALWAYS_RANKED_MAPS, Math.ceil(Math.max(0, ...current.map((p) => p.maps_played)) / 2))
  return current
    .filter((p) => p.maps_played >= min)
    .sort((a, b) => b.kd - a.kd || b.kills - a.kills)
    .slice(0, TOP_PLAYERS)
}
