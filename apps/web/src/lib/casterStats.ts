/**
 * Caster stat sheets (step 8). Pure functions, no I/O. The database (caster_save_stats) re-checks
 * all of this; these give casters the same answers before they press Save.
 *
 * A sheet has one entry per map number, two sides of up to 4 lines each. A line's `key` is the
 * player's Discord id (only ever returned to casters, Admin and Staff by stat_player_options),
 * `i:<id>` for someone with no account yet (imported, or added by name before), or `new:<name>` for
 * someone typed in by name: saving adds them, and Staff link their account once they join.
 */
import { SERIES_MAX_MAPS } from './reporting'

export const SIDE_MAX = 4
export const STAT_MAX = 300
export const MAX_SHEET_SHOTS = 6
export const NOTES_MAX = 1000
export const NEW_NAME_MIN = 2
export const NEW_NAME_MAX = 40

export type Side = 'home' | 'away'

export interface StatLine {
  key: string
  name: string
  kills: number | null
  deaths: number | null
}

export interface SheetMap {
  number: number
  home: StatLine[]
  away: StatLine[]
  /** Storage paths: casters/{match}/map{n}-<id>.webp */
  screenshots: string[]
}

export interface Sheet {
  maps: SheetMap[]
  notes: string
}

export const emptyLine = (): StatLine => ({ key: '', name: '', kills: null, deaths: null })

export function emptySheetMap(number: number): SheetMap {
  return {
    number,
    home: Array.from({ length: SIDE_MAX }, emptyLine),
    away: Array.from({ length: SIDE_MAX }, emptyLine),
    screenshots: [],
  }
}

export function emptySheet(mapCount: number): Sheet {
  return { maps: Array.from({ length: mapCount }, (_, i) => emptySheetMap(i + 1)), notes: '' }
}

/** A line for someone typed in by name (no account, not in the Discord). Null if the name is too short or long. */
export function newPlayer(typed: string): Pick<StatLine, 'key' | 'name'> | null {
  const name = typed.trim().replace(/\s+/g, ' ')
  if (name.length < NEW_NAME_MIN || name.length > NEW_NAME_MAX) return null
  return { key: `new:${name.toLowerCase()}`, name }
}
export const isNewPlayer = (key: string) => key.startsWith('new:')

export const isBlank = (l: StatLine) => !l.key && l.kills == null && l.deaths == null
const filled = (lines: StatLine[]) => lines.filter((l) => !isBlank(l))
/** A map is saved once any line on it is filled in. */
export const mapHasStats = (m: SheetMap) => filled(m.home).length + filled(m.away).length > 0

export function kd(kills: number | null, deaths: number | null): string {
  if (kills == null || deaths == null) return '—'
  return deaths === 0 ? kills.toFixed(2) : (kills / deaths).toFixed(2)
}

/** Storage path for a scoreboard screenshot (n is the 1-based map number). */
export function casterShotPath(matchId: string, mapNumber: number, id: string, ext = 'webp'): string {
  return `casters/${matchId}/map${mapNumber}-${id}.${ext}`
}

export interface SheetIssue {
  /** Map number, or 0 for the whole sheet. */
  map: number
  message: string
}

/** Everything that would stop caster_save_stats from accepting the sheet. */
export function validateSheet(sheet: Sheet, maxMaps = SERIES_MAX_MAPS): SheetIssue[] {
  const issues: SheetIssue[] = []
  if (sheet.notes.length > NOTES_MAX) issues.push({ map: 0, message: `Notes are limited to ${NOTES_MAX} characters.` })
  for (const m of sheet.maps) {
    if (m.number < 1 || m.number > maxMaps) issues.push({ map: m.number, message: `Map numbers go from 1 to ${maxMaps}.` })
    if (!mapHasStats(m)) {
      if (m.screenshots.length) issues.push({ map: m.number, message: 'Enter the players for this map, or remove its screenshots.' })
      continue
    }
    const add = (message: string) => issues.push({ map: m.number, message })
    const home = filled(m.home)
    const away = filled(m.away)
    if (!home.length || !away.length) add('Enter at least one player for each team.')
    if (home.length > SIDE_MAX || away.length > SIDE_MAX) add(`At most ${SIDE_MAX} players per team.`)
    const all = [...home, ...away]
    if (all.some((l) => !l.key)) add('Choose a player for every row with numbers.')
    if (all.some((l) => l.kills == null || l.deaths == null)) add('Enter kills and deaths for every player.')
    if (all.some((l) => (l.kills ?? 0) > STAT_MAX || (l.deaths ?? 0) > STAT_MAX)) add(`Kills and deaths go up to ${STAT_MAX}.`)
    const keys = all.map((l) => l.key).filter(Boolean)
    if (new Set(keys).size !== keys.length) add('A player is listed twice on this map.')
    if (m.screenshots.length > MAX_SHEET_SHOTS) add(`At most ${MAX_SHEET_SHOTS} screenshots per map.`)
  }
  return issues
}

/** A team's deaths are the other team's kills plus a few suicides, so a bigger gap is usually a typo. */
const EXTRA_DEATHS = 6

/** "Kills 70 but deaths 83" between the two teams of a full map, or null when the totals fit. */
function totalsWarning(number: number, killers: StatLine[], victims: StatLine[], teams: string): string | null {
  if ([...killers, ...victims].some((l) => l.kills == null || l.deaths == null)) return null
  const kills = killers.reduce((n, l) => n + l.kills!, 0)
  const deaths = victims.reduce((n, l) => n + l.deaths!, 0)
  if (kills <= deaths && deaths - kills <= EXTRA_DEATHS) return null
  return `Map ${number}: ${teams.replace('%k', String(kills)).replace('%d', String(deaths))}. Check the numbers for a typo.`
}

/** Saved anyway, but worth a look: maps short of 4 players a side, or kills that don't fit the deaths. */
export function sheetWarnings(sheet: Sheet, tags: Record<Side, string> = { home: 'Home', away: 'Away' }): string[] {
  return sheet.maps.filter(mapHasStats).flatMap((m) => {
    const home = filled(m.home)
    const away = filled(m.away)
    if (home.length < SIDE_MAX || away.length < SIDE_MAX) {
      return [`Map ${m.number} has ${home.length} and ${away.length} players (4 each expected).`]
    }
    return [
      totalsWarning(m.number, home, away, `${tags.home} has %k kills but ${tags.away} has %d deaths`),
      totalsWarning(m.number, away, home, `${tags.away} has %k kills but ${tags.home} has %d deaths`),
    ].filter((w): w is string => w !== null)
  })
}

/** The JSON caster_save_stats expects. Maps with no lines are left out (an empty list clears the sheet). */
export function toSheetPayload(sheet: Sheet) {
  return {
    notes: sheet.notes.trim(),
    maps: sheet.maps.filter(mapHasStats).map((m) => ({
      number: m.number,
      screenshots: m.screenshots,
      players: (['home', 'away'] as const).flatMap((side) =>
        filled(m[side]).map((l) => ({
          key: l.key,
          ...(isNewPlayer(l.key) ? { name: l.name } : {}),
          side,
          kills: l.kills ?? 0,
          deaths: l.deaths ?? 0,
        })),
      ),
    })),
  }
}

export interface StoredLine {
  map_number: number
  side: Side
  key: string
  name: string
  kills: number
  deaths: number
}

/** Rebuilds the form from caster_sheet(): at least `mapCount` maps, 4 rows per side. */
export function fromStoredSheet(
  stored: { lines: StoredLine[]; notes: string | null; screenshots: Record<string, string[]> },
  mapCount: number,
  maxMaps = SERIES_MAX_MAPS,
): Sheet {
  const highest = Math.max(mapCount, ...stored.lines.map((l) => l.map_number), ...Object.keys(stored.screenshots).map(Number))
  const sheet = emptySheet(Math.min(maxMaps, Math.max(1, highest)))
  for (const m of sheet.maps) {
    for (const side of ['home', 'away'] as const) {
      const lines = stored.lines
        .filter((l) => l.map_number === m.number && l.side === side)
        .map((l) => ({ key: l.key, name: l.name, kills: l.kills, deaths: l.deaths }))
      m[side] = [...lines, ...Array.from({ length: Math.max(0, SIDE_MAX - lines.length) }, emptyLine)]
    }
    m.screenshots = stored.screenshots[String(m.number)] ?? []
  }
  sheet.notes = stored.notes ?? ''
  return sheet
}

/** The highest map number with stats: more than the confirmed result has means the sheet is flagged. */
export const sheetMapCount = (sheet: Sheet) => Math.max(0, ...sheet.maps.filter(mapHasStats).map((m) => m.number))
