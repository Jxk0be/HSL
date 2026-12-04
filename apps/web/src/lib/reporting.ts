/**
 * Match report form logic. Pure functions, no I/O. The database (submit_report) re-checks all of
 * this; these give captains the same answers before they press Submit.
 *
 * Captains report map results only (mode, map, scores, optional screenshots). Player stats come
 * from casters; PlayerRow, kd, parseStat and parsePastedRow are kept for StatGrid (casters).
 */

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
  /** Index of the map that decided the series (someone reached 3), or -1. */
  decidedAt: number
  finished: boolean
}

/** Series score from the maps whose scores are filled in (ties and blanks count for nobody). */
export function seriesState(maps: Pick<ReportMap, 'homeScore' | 'awayScore'>[]): SeriesState {
  let home = 0
  let away = 0
  let decidedAt = -1
  maps.forEach((m, i) => {
    if (m.homeScore == null || m.awayScore == null || m.homeScore === m.awayScore) return
    if (m.homeScore > m.awayScore) home++
    else away++
    if (decidedAt < 0 && (home === 3 || away === 3)) decidedAt = i
  })
  return { home, away, decidedAt, finished: decidedAt >= 0 }
}

/** How many map cards the form should show: at least 3, one more while undecided, max 5. */
export function mapsNeeded(maps: Pick<ReportMap, 'homeScore' | 'awayScore'>[]): number {
  const s = seriesState(maps)
  if (s.finished) return Math.max(3, s.decidedAt + 1)
  const played = maps.filter((m) => m.homeScore != null && m.awayScore != null).length
  return Math.min(5, Math.max(3, played + 1))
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

/** Everything that would stop submit_report from accepting the report. */
export function validateReport(maps: ReportMap[]): ReportIssue[] {
  const issues: ReportIssue[] = []
  if (maps.length < 3 || maps.length > 5) issues.push({ map: -1, message: 'A series is 3 to 5 maps.' })
  const s = seriesState(maps)
  if (!s.finished) issues.push({ map: -1, message: 'The series isn’t finished: one team needs 3 map wins.' })
  if (s.finished && s.decidedAt < maps.length - 1) {
    issues.push({ map: s.decidedAt + 1, message: 'This map was played after the series was decided. Remove it.' })
  }

  maps.forEach((m, i) => {
    const add = (message: string) => issues.push({ map: i, message })
    if (!m.modeId) add('Choose a mode.')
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

/** "Series winner: Team X 3–1" for the live summary; null until a team has 3 map wins. */
export function seriesWinner(
  maps: Pick<ReportMap, 'homeScore' | 'awayScore'>[],
  home: { name: string },
  away: { name: string },
): string | null {
  const s = seriesState(maps)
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
