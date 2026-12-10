/**
 * Match report form logic. Pure functions, no I/O. The database (submit_report) re-checks all of
 * this; these give captains the same answers before they press Submit.
 *
 * Captains report map results only (mode, map, scores, optional screenshots). Player stats come
 * from casters; PlayerRow, kd, parseStat and parsePastedRow are kept for StatGrid (casters).
 *
 * Series are best-of-3 unless the match says otherwise (matches.best_of: the playoff final is
 * best-of-5; wins_needed(best_of) in SQL). Each map number can have a fixed mode
 * (game_modes.series_slot): map 1 Hardpoint, map 2 Hijack, map 3 S&D; playoff rounds have their own
 * order (public.match_mode_slots, passed to slotModes).
 */

/** Map wins needed to take a series (best-of-3). Mirrors public.series_wins_needed(). */
export const SERIES_WINS = 2
/** Most maps a series can have. Mirrors public.series_max_maps(). */
export const SERIES_MAX_MAPS = 3
/** Fewest maps a finished series can have. */
export const SERIES_MIN_MAPS = SERIES_WINS

/** Map wins needed in a best-of-N (2 in a Bo3, 3 in a Bo5). Mirrors public.wins_needed(). */
export function winsNeeded(bestOf: number | null | undefined = SERIES_MAX_MAPS): number {
  return Math.floor(((bestOf ?? SERIES_MAX_MAPS) + 1) / 2)
}

/**
 * The series score a forfeit shows for one team: the winner gets SERIES_WINS (2–0, as in
 * match_results_v); the team that forfeited, and both teams in a double forfeit, get 0.
 */
export function forfeitScore(
  m: { forfeitTeamId: string | null; doubleForfeit?: boolean | null; bestOf?: number | null },
  teamId: string,
): number {
  return m.doubleForfeit || m.forfeitTeamId === teamId ? 0 : winsNeeded(m.bestOf)
}

/** A side's series score for display: forfeits come out as 2–0 (forfeitScore), anything else as stored (0 when empty). */
export function seriesScore(
  m: {
    status: string
    homeSeries: number | null
    awaySeries: number | null
    forfeitTeamId: string | null
    doubleForfeit?: boolean | null
    bestOf?: number | null
    home: { id: string }
    away: { id: string }
  },
  side: 'home' | 'away',
): number {
  if (m.status === 'forfeit') return forfeitScore(m, m[side].id)
  return (side === 'home' ? m.homeSeries : m.awaySeries) ?? 0
}

export const PLAYERS_PER_SIDE = 4
export const MAX_SCREENSHOTS = 6
export const LIMITS = { kills: 500, deaths: 500, score: 100_000, mapScore: 100_000 } as const

export type StatField = 'kills' | 'deaths' | 'score'
export const STAT_FIELDS: readonly StatField[] = ['kills', 'deaths', 'score']

export interface PlayerRow {
  userId: string
  teamId: string
  kills: number | null
  deaths: number | null
  score: number | null
}

export interface ReportMap {
  modeId: string
  mapId: string
  homeScore: number | null
  awayScore: number | null
  /** Uploaded storage paths (optional, up to MAX_SCREENSHOTS). */
  screenshots: string[]
}

export interface Sides {
  homeTeamId: string
  awayTeamId: string
}

export function emptyRows(sides: Sides, home: string[] = [], away: string[] = []): PlayerRow[] {
  const row = (teamId: string, userId = ''): PlayerRow => ({ userId, teamId, kills: null, deaths: null, score: null })
  return [
    ...Array.from({ length: PLAYERS_PER_SIDE }, (_, i) => row(sides.homeTeamId, home[i])),
    ...Array.from({ length: PLAYERS_PER_SIDE }, (_, i) => row(sides.awayTeamId, away[i])),
  ]
}

export function emptyMap(): ReportMap {
  return { modeId: '', mapId: '', homeScore: null, awayScore: null, screenshots: [] }
}

export interface SeriesState {
  home: number
  away: number
  /** Index of the map that decided the series (someone reached SERIES_WINS), or -1. */
  decidedAt: number
  finished: boolean
}

/** Series score from the maps whose scores are filled in (ties and blanks count for nobody). */
export function seriesState(maps: Pick<ReportMap, 'homeScore' | 'awayScore'>[], bestOf = SERIES_MAX_MAPS): SeriesState {
  const need = winsNeeded(bestOf)
  let home = 0
  let away = 0
  let decidedAt = -1
  maps.forEach((m, i) => {
    if (m.homeScore == null || m.awayScore == null || m.homeScore === m.awayScore) return
    if (m.homeScore > m.awayScore) home++
    else away++
    if (decidedAt < 0 && (home === need || away === need)) decidedAt = i
  })
  return { home, away, decidedAt, finished: decidedAt >= 0 }
}

/** How many map cards the form should show: at least the wins needed, one more while undecided, max best-of. */
export function mapsNeeded(maps: Pick<ReportMap, 'homeScore' | 'awayScore'>[], bestOf = SERIES_MAX_MAPS): number {
  const min = winsNeeded(bestOf)
  const s = seriesState(maps, bestOf)
  if (s.finished) return Math.max(min, s.decidedAt + 1)
  const played = maps.filter((m) => m.homeScore != null && m.awayScore != null).length
  return Math.min(bestOf, Math.max(min, played + 1))
}

/**
 * The fixed mode for each map number (index 0 = map 1); null = any mode. `order` is the match's
 * public.match_mode_slots() (series_slot per map: playoff rounds have their own order, e.g.
 * HP → S&D → Hijack); without it, map n uses series_slot n (the regular season).
 */
export function slotModes<T extends { active: boolean; seriesSlot: number | null }>(
  modes: T[],
  bestOf = SERIES_MAX_MAPS,
  order?: (number | null)[] | null,
): (T | null)[] {
  return Array.from({ length: bestOf }, (_, i) => {
    const slot = order ? (order[i] ?? null) : i + 1
    return slot === null ? null : (modes.find((m) => m.active && m.seriesSlot === slot) ?? null)
  })
}

export function kd(kills: number | null, deaths: number | null): string {
  if (kills == null || deaths == null) return '—'
  return deaths === 0 ? kills.toFixed(2) : (kills / deaths).toFixed(2)
}

/** Whole number from user input ('' -> null); rejects anything that isn't digits. */
export function parseStat(raw: string): number | null | undefined {
  const s = raw.trim().replace(/[,\s]/g, '')
  if (s === '') return null
  if (!/^\d+$/.test(s)) return undefined
  return Number(s)
}

/**
 * Splits a pasted spreadsheet row (tabs, commas or spaces) into numbers. Returns null when any
 * cell isn't a whole number, so a bad paste changes nothing.
 */
export function parsePastedRow(text: string): number[] | null {
  // Spreadsheets copy cells with tabs (and may keep "3,400" thousands commas inside a cell).
  const trimmed = text.trim()
  const cells = (trimmed.includes('\t') ? trimmed.split('\t') : trimmed.split(/[\s,;]+/)).filter((c) => c.trim() !== '')
  if (!cells.length) return null
  const nums = cells.map((c) => parseStat(c))
  return nums.every((n): n is number => typeof n === 'number') ? nums : null
}

/** Storage path for a screenshot: matches/{match}/{team}/map{n}-{i}.webp (n is 1-based). */
export function screenshotPath(matchId: string, teamId: string, mapNumber: number, index: number | string, ext = 'webp'): string {
  return `matches/${matchId}/${teamId}/map${mapNumber}-${index}.${ext}`
}

export interface ReportIssue {
  /** 0-based map index, or -1 for the whole series. */
  map: number
  message: string
}

/**
 * Everything that would stop submit_report from accepting the report. `fixed` is slotModes():
 * the mode each map number must be played on (null = any).
 */
export function validateReport(
  maps: ReportMap[],
  fixed: ({ id: string; name: string } | null)[] = [],
  bestOf = SERIES_MAX_MAPS,
): ReportIssue[] {
  const issues: ReportIssue[] = []
  const need = winsNeeded(bestOf)
  if (maps.length < need || maps.length > bestOf) {
    issues.push({ map: -1, message: `A series is ${need} to ${bestOf} maps.` })
  }
  const s = seriesState(maps, bestOf)
  if (!s.finished) issues.push({ map: -1, message: `The series isn’t finished: one team needs ${need} map wins.` })
  if (s.finished && s.decidedAt < maps.length - 1) {
    issues.push({ map: s.decidedAt + 1, message: 'This map was played after the series was decided. Remove it.' })
  }

  maps.forEach((m, i) => {
    const add = (message: string) => issues.push({ map: i, message })
    const slot = fixed[i]
    if (!m.modeId) add('Choose a mode.')
    else if (slot && m.modeId !== slot.id) add(`Map ${i + 1} is always ${slot.name}.`)
    if (!m.mapId) add('Choose a map.')
    if (m.homeScore == null || m.awayScore == null) add('Enter both scores.')
    else if (m.homeScore === m.awayScore) add('A map can’t end in a tie.')
    else if (m.homeScore > LIMITS.mapScore || m.awayScore > LIMITS.mapScore) add('A score is too large. Check for typos.')
    if (m.screenshots.length > MAX_SCREENSHOTS) add(`At most ${MAX_SCREENSHOTS} screenshots.`)
  })
  return issues
}

/** The JSON submit_report expects. Call only after validateReport returns no issues. */
export function toPayload(maps: ReportMap[]) {
  return {
    maps: maps.map((m, i) => ({
      number: i + 1,
      mode_id: m.modeId,
      map_id: m.mapId,
      home_score: m.homeScore,
      away_score: m.awayScore,
      screenshots: m.screenshots,
    })),
  }
}

/** Turns a stored report (or old Discord draft) back into form state (for resubmitting). */
export function fromSubmission(row: { maps: unknown; screenshot_paths: string[] }): ReportMap[] {
  const maps = (Array.isArray(row.maps) ? row.maps : []) as {
    number: number
    mode_id: string
    map_id: string
    home_score: number | null
    away_score: number | null
  }[]
  return maps.map((m) => ({
    modeId: m.mode_id ?? '',
    mapId: m.map_id ?? '',
    homeScore: m.home_score ?? null,
    awayScore: m.away_score ?? null,
    screenshots: row.screenshot_paths.filter((p) => p.includes(`/map${m.number}-`)),
  }))
}

/** "Series winner: Team X 2–1" for the live summary; null until a team has SERIES_WINS map wins. */
export function seriesWinner(
  maps: Pick<ReportMap, 'homeScore' | 'awayScore'>[],
  home: { name: string },
  away: { name: string },
  bestOf = SERIES_MAX_MAPS,
): string | null {
  const s = seriesState(maps, bestOf)
  if (!s.finished) return null
  return s.home > s.away ? `${home.name} ${s.home}–${s.away}` : `${away.name} ${s.away}–${s.home}`
}

export type MismatchField = 'played' | 'mode' | 'map' | 'home_score' | 'away_score' | 'team' | 'kills' | 'deaths' | 'score'

const FIELD_LABELS: Record<string, string> = {
  played: 'whether it was played',
  mode: 'mode',
  map: 'map',
  home_score: 'home score',
  away_score: 'away score',
  team: 'team',
  kills: 'kills',
  deaths: 'deaths',
  score: 'score',
}

export interface MismatchSummary {
  map_number: number
  kind: 'map_score' | 'player_stat'
  field: string
  player: string | null
  resolved: boolean
}

/** "Map 2: away score" style lines for captains (never the values). Captain reports only differ on maps. */
export function describeMismatch(m: MismatchSummary): string {
  return `Map ${m.map_number}: ${FIELD_LABELS[m.field] ?? m.field}`
}
