/**
 * Parses /report modal lines like "Hardpoint | Vista | 250-187" (home score first). When a map
 * number has a fixed mode (game_modes.series_slot), "Vista | 250-187" is enough. Pure and tested
 * in report_parse_test.ts. Mirrors the site's series rules (src/lib/reporting.ts) and
 * submit_report(): best-of-3 (2 to 3 maps, first to 2) or, for matches.best_of = 5 (the playoff
 * final), best-of-5 (3 to 5 maps, first to 3); nothing after the decider, no ties, map legal
 * in mode, each map number's fixed mode (maps 4 and 5 have none).
 */

/** Map wins needed (public.series_wins_needed()) and the most maps (public.series_max_maps()). */
export const SERIES_WINS = 2
export const SERIES_MAX_MAPS = 3

/** Map wins needed for a best-of-N series (public.wins_needed()). */
export const winsNeeded = (bestOf: number) => Math.floor(bestOf / 2) + 1

export interface NamedItem {
  id: string
  name: string
}

export interface ParsedMap {
  number: number
  mode_id: string
  map_id: string
  home_score: number
  away_score: number
  modeName: string
  mapName: string
}

export type ParseResult = { ok: true; maps: ParsedMap[] } | { ok: false; errors: string[] }

const compact = (s: string) => s.toLowerCase().replace(/[^a-z0-9]/g, '')

/** True when the letters of `abbr` appear in order in `name`, starting with its first letter ("snd" → "Search and Destroy"). */
function isAbbreviation(abbr: string, name: string): boolean {
  const a = compact(abbr)
  const n = compact(name)
  if (!a || a[0] !== n[0]) return false
  let i = 0
  for (const ch of n) if (ch === a[i]) i++
  return i === a.length
}

/** Exact name (any case), else the only name it is a prefix of, else the only abbreviation match. */
export function matchName(input: string, items: NamedItem[]): { item?: NamedItem; error?: string } {
  const q = input.trim().toLowerCase()
  if (!q) return { error: 'is missing' }
  const exact = items.find((i) => i.name.toLowerCase() === q || compact(i.name) === compact(q))
  if (exact) return { item: exact }
  for (const candidates of [items.filter((i) => i.name.toLowerCase().startsWith(q)), items.filter((i) => isAbbreviation(q, i.name))]) {
    if (candidates.length === 1) return { item: candidates[0] }
    if (candidates.length > 1) return { error: `"${input.trim()}" matches ${candidates.map((p) => p.name).join(', ')}; type more of it` }
  }
  return { error: `"${input.trim()}" isn't one of: ${items.map((i) => i.name).join(', ')}` }
}

export function parseReportLines(
  lines: string[],
  data: { modes: NamedItem[]; maps: NamedItem[]; legal: Set<string>; slots?: (NamedItem | null)[]; bestOf?: number; fixedMaps?: (NamedItem | null)[] },
): ParseResult {
  const maxMaps = data.bestOf ?? SERIES_MAX_MAPS
  const need = winsNeeded(maxMaps)
  const errors: string[] = []
  const maps: ParsedMap[] = []
  const filled = lines.map((l) => l.trim())
  // Ignore trailing blank inputs, but not gaps in the middle.
  let last = filled.length - 1
  while (last >= 0 && !filled[last]) last--
  const used = filled.slice(0, last + 1)

  if (used.length < need) errors.push(`A series is at least ${need} maps: fill in maps 1 to ${need}.`)
  if (used.length > maxMaps) errors.push(`A series is at most ${maxMaps} maps.`)

  used.forEach((line, i) => {
    const n = i + 1
    if (!line) {
      errors.push(`Map ${n}: empty. Fill in every map up to the last one played.`)
      return
    }
    const slot = data.slots?.[i] ?? null
    const parts = line.split(/\s*[|/,]\s*/).filter((p) => p !== '')
    // The map veto already settled the mode and map: only the score is left to write.
    const fixed = slot ? (data.fixedMaps?.[i] ?? null) : null
    if (fixed && parts.length === 1) parts.unshift(fixed.name)
    if (parts.length !== 3 && !(slot && parts.length === 2)) {
      errors.push(
        fixed
          ? `Map ${n}: write just the score, e.g. "250-187" (${fixed.name}, from the map veto).`
          : slot
          ? `Map ${n}: write it as "Map | home-away", e.g. "Vista | 250-187" (map ${n} is always ${slot.name}).`
          : `Map ${n}: write it as "Mode | Map | home-away", e.g. "Hardpoint | Vista | 250-187".`,
      )
      return
    }
    const [modeIn, mapIn, scoreIn] = (parts.length === 2 ? [slot!.name, ...parts] : parts) as [string, string, string]
    const score = /^(\d{1,6})\s*[-–:x]\s*(\d{1,6})$/i.exec(scoreIn)
    const mode = matchName(modeIn, data.modes)
    if (slot && mode.item && mode.item.id !== slot.id) {
      errors.push(`Map ${n}: map ${n} is always ${slot.name}, not ${mode.item.name}.`)
      return
    }
    const map = fixed ? matchName(mapIn, [fixed]) : matchName(mapIn, data.maps)
    if (fixed && !map.item) {
      errors.push(`Map ${n}: the map veto says ${fixed.name}. If you played a different map, ask League Staff to change it first.`)
      return
    }
    if (mode.error) errors.push(`Map ${n}: mode ${mode.error}.`)
    if (map.error) errors.push(`Map ${n}: map ${map.error}.`)
    if (!score) errors.push(`Map ${n}: score "${scoreIn}" should look like 250-187 (home first).`)
    if (!mode.item || !map.item || !score) return
    if (!data.legal.has(`${map.item.id}:${mode.item.id}`)) {
      errors.push(`Map ${n}: ${map.item.name} isn't played in ${mode.item.name}.`)
      return
    }
    const home = Number(score[1])
    const away = Number(score[2])
    if (home === away) {
      errors.push(`Map ${n}: a map can't end in a tie (${home}-${away}).`)
      return
    }
    maps.push({ number: n, mode_id: mode.item.id, map_id: map.item.id, home_score: home, away_score: away, modeName: mode.item.name, mapName: map.item.name })
  })

  if (!errors.length) {
    let h = 0
    let a = 0
    maps.forEach((m) => {
      if (h === need || a === need) errors.push(`Map ${m.number}: played after the series was decided. Remove it.`)
      if (m.home_score > m.away_score) h++
      else a++
    })
    if (h < need && a < need) errors.push(`The series isn't finished (${h}-${a}): one team needs ${need} map wins.`)
  }
  return errors.length ? { ok: false, errors } : { ok: true, maps }
}

/** Series score from parsed maps. */
export function seriesOf(maps: Pick<ParsedMap, 'home_score' | 'away_score'>[]): { home: number; away: number } {
  return maps.reduce((s, m) => (m.home_score > m.away_score ? { ...s, home: s.home + 1 } : { ...s, away: s.away + 1 }), { home: 0, away: 0 })
}
