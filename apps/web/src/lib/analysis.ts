/**
 * Control center → Analysis (staff only): the suggested skill tier and the per-player career
 * aggregation. Data comes from admin_player_analysis (one row per player key) and
 * admin_player_career (raw lines and matches for one key); every ratio here is computed from
 * summed kills/deaths/maps, never by averaging averages. The tier is advice text for staff, never
 * an instruction: it speaks of skill tiers only (divisions go by rank, see lib/divisionRanks.ts).
 */
import { kd } from './playerStats'

// ---------------------------------------------------------------------------------------------
// Table rows and the suggested tier
// ---------------------------------------------------------------------------------------------

export type PlayerKind = 'player' | 'member' | 'imported' | 'other'

export interface AnalysisRow extends Record<string, unknown> {
  player_key: string
  user_id: string | null
  kind: PlayerKind
  name: string
  activision_id: string | null
  discord_username: string | null
  avatar_url: string | null
  calling_card: string | null
  aliases: string[]
  team_id: string | null
  team_name: string | null
  team_tag: string | null
  team_logo_url: string | null
  team_names: string[]
  seasons: number
  maps: number
  kills: number
  deaths: number
  kd: number
  map_wins: number
  win_pct: number
  matches: number
  series_wins: number
  series_losses: number
  mvps: number
  championships: number
  recent_maps: number
  recent_kills: number
  recent_deaths: number
  last_played: string | null
  hidden: boolean
  hidden_reason: string | null
}

/** Fewer maps than this: no tier at all. */
export const MIN_MAPS_FOR_TIER = 3
/** Fewer maps than this: a tier, flagged as a small sample. */
export const SOLID_SAMPLE_MAPS = 10
/** Trend needs this many recent maps (the SQL sends the last 10) and this many earlier ones. */
export const TREND_RECENT_MAPS = 6
export const TREND_EARLIER_MAPS = 4
/** A K/D change smaller than this is "steady". */
export const TREND_STEP = 0.15

export type TierId = 'top' | 'upper' | 'middle' | 'lower' | 'unknown'
export const TIER_LABELS: Record<TierId, string> = {
  top: 'Top tier',
  upper: 'Upper tier',
  middle: 'Mid tier',
  lower: 'Lower tier',
  unknown: 'Not enough data',
}
const TIER_PHRASE: Record<Exclude<TierId, 'unknown'>, string> = {
  top: 'a top-tier player',
  upper: 'an upper-tier player',
  middle: 'a mid-tier player',
  lower: 'a lower-tier player',
}

export type Sample = 'too_small' | 'small' | 'ok'
export const sampleOf = (maps: number): Sample =>
  maps < MIN_MAPS_FOR_TIER ? 'too_small' : maps < SOLID_SAMPLE_MAPS ? 'small' : 'ok'

export interface Trend {
  direction: 'up' | 'down' | 'steady'
  /** Recent K/D minus earlier K/D. */
  delta: number
  recentKd: number
  earlierKd: number
  recentMaps: number
}

/** Recent form (last up to 10 maps) against everything before it; null when there aren't enough maps for either. */
export function trendOf(r: Pick<AnalysisRow, 'maps' | 'kills' | 'deaths' | 'recent_maps' | 'recent_kills' | 'recent_deaths'>): Trend | null {
  const earlierMaps = r.maps - r.recent_maps
  if (r.recent_maps < TREND_RECENT_MAPS || earlierMaps < TREND_EARLIER_MAPS) return null
  const recentKd = kd(r.recent_kills, r.recent_deaths)
  const earlierKd = kd(r.kills - r.recent_kills, r.deaths - r.recent_deaths)
  const delta = Math.round((recentKd - earlierKd) * 100) / 100
  return { direction: delta >= TREND_STEP ? 'up' : delta <= -TREND_STEP ? 'down' : 'steady', delta, recentKd, earlierKd, recentMaps: r.recent_maps }
}

/** Share of `pool` below `value` (ties count half), 0–100. */
export function percentileOf(value: number, pool: readonly number[]): number {
  if (!pool.length) return 50
  const below = pool.filter((v) => v < value).length
  const equal = pool.filter((v) => v === value).length
  return Math.round(((below + equal / 2) / pool.length) * 100)
}

/** Players compared against: those with enough maps (the leaderboard's bar: half the most maps, at most 5). */
export function poolMinMaps(rows: readonly Pick<AnalysisRow, 'maps'>[]): number {
  const most = rows.reduce((n, r) => Math.max(n, r.maps), 0)
  return Math.max(1, Math.min(5, Math.ceil(most / 2)))
}

export interface Assessment {
  tier: TierId
  label: string
  /** 0–100, null without a tier. */
  score: number | null
  kdPct: number
  winPct: number
  sample: Sample
  trend: Trend | null
  /** Rank by score among pool players with a tier (1 = best); null outside the pool. */
  rank: number | null
  rankedOf: number
  /** One plain suggestion line. */
  suggestion: string
  /** Why: K/D percentile, map win %, sample size, trend. */
  reasons: string[]
}

const tierFor = (score: number): Exclude<TierId, 'unknown'> =>
  score >= 80 ? 'top' : score >= 60 ? 'upper' : score >= 35 ? 'middle' : 'lower'

const mapsText = (n: number) => `${n} map${n === 1 ? '' : 's'}`
const ordinalTop = (pct: number) => (pct >= 50 ? `top ${Math.max(1, 100 - pct)}%` : `bottom ${Math.max(1, pct)}%`)

/**
 * Score = 65% K/D percentile + 35% map win % percentile (both against the pool), ±5 for a clear
 * trend. Tiers: 80+ top, 60+ upper, 35+ mid, below that lower.
 */
export function assessAll(rows: readonly AnalysisRow[]): Map<string, Assessment> {
  const min = poolMinMaps(rows)
  const pool = rows.filter((r) => r.maps >= min)
  const kds = pool.map((r) => kd(r.kills, r.deaths))
  const wins = pool.map((r) => r.win_pct)

  const out = new Map<string, Assessment>()
  for (const r of rows) {
    const playerKd = kd(r.kills, r.deaths)
    const kdPct = percentileOf(playerKd, kds)
    const winPct = percentileOf(r.win_pct, wins)
    const sample = sampleOf(r.maps)
    const trend = trendOf(r)
    const bonus = trend?.direction === 'up' ? 5 : trend?.direction === 'down' ? -5 : 0
    const score = sample === 'too_small' ? null : Math.max(0, Math.min(100, Math.round(0.65 * kdPct + 0.35 * winPct + bonus)))
    const tier: TierId = score == null ? 'unknown' : tierFor(score)

    let suggestion: string
    if (tier === 'unknown') suggestion = `Only ${mapsText(r.maps)}: too few to suggest a tier.`
    else if (sample === 'small') suggestion = `Early stats suggest ${TIER_PHRASE[tier]} (only ${mapsText(r.maps)}, so treat this lightly).`
    else suggestion = `Stats suggest ${TIER_PHRASE[tier]}.`

    const reasons = [
      `K/D ${playerKd.toFixed(2)}: higher than ${kdPct}% of the ${pool.length} players with ${min}+ maps (${ordinalTop(kdPct)}).`,
      `Map win ${r.win_pct.toFixed(1)}%: higher than ${winPct}% of them.`,
      sample === 'ok'
        ? `${mapsText(r.maps)} played: a fair sample.`
        : sample === 'small'
          ? `Only ${mapsText(r.maps)} played: a small sample.`
          : `Only ${mapsText(r.maps)} played: too few to judge.`,
      trend
        ? trend.direction === 'steady'
          ? `Trend: steady (K/D ${trend.recentKd.toFixed(2)} over the last ${trend.recentMaps} maps, ${trend.earlierKd.toFixed(2)} before).`
          : `Trend: K/D ${trend.direction} ${Math.abs(trend.delta).toFixed(2)} over the last ${trend.recentMaps} maps (${trend.recentKd.toFixed(2)}, was ${trend.earlierKd.toFixed(2)}).`
        : 'Trend: not enough maps to tell yet.',
    ]
    out.set(r.player_key, { tier, label: TIER_LABELS[tier], score, kdPct, winPct, sample, trend, rank: null, rankedOf: 0, suggestion, reasons })
  }

  // Ranked against each other: players in the pool (enough maps) with a tier.
  const inPool = new Set(pool.map((r) => r.player_key))
  const scored = [...out.entries()].filter(([k, a]) => a.score != null && inPool.has(k)).sort((a, b) => b[1].score! - a[1].score!)
  scored.forEach(([, a], i) => {
    // Equal scores share a rank.
    const prev = i > 0 ? scored[i - 1]![1] : null
    a.rank = prev && prev.score === a.score ? prev.rank : i + 1
    a.rankedOf = scored.length
  })
  return out
}

/** Search by name, Activision ID, any earlier name, Discord name or team (name or tag). */
export function matchesSearch(r: AnalysisRow, q: string): boolean {
  const s = q.trim().toLowerCase()
  if (!s) return true
  return [r.name, r.activision_id, r.discord_username, r.team_name, r.team_tag, ...r.aliases, ...r.team_names]
    .some((v) => v?.toLowerCase().includes(s))
}

export type AnalysisSortKey = 'name' | 'team' | 'seasons' | 'maps' | 'kills' | 'deaths' | 'kd' | 'win_pct' | 'series' | 'championships' | 'tier'

/** Sort rows; `tier` sorts by score (no tier last). Ties: K/D then kills then name. */
export function sortAnalysis(rows: readonly AnalysisRow[], key: AnalysisSortKey, dir: 'asc' | 'desc', assess: Map<string, Assessment>): AnalysisRow[] {
  const sign = dir === 'asc' ? 1 : -1
  const val = (r: AnalysisRow): number | string | null => {
    switch (key) {
      case 'name': return r.name.toLowerCase()
      case 'team': return r.team_tag?.toLowerCase() ?? null
      case 'kd': return kd(r.kills, r.deaths)
      case 'series': return r.series_wins - r.series_losses
      case 'tier': return assess.get(r.player_key)?.score ?? null
      default: return r[key]
    }
  }
  return [...rows].sort((a, b) => {
    const x = val(a)
    const y = val(b)
    if (x == null && y != null) return 1
    if (y == null && x != null) return -1
    if (x != null && y != null && x !== y) return (x < y ? -1 : 1) * sign
    return kd(b.kills, b.deaths) - kd(a.kills, a.deaths) || b.kills - a.kills || a.name.localeCompare(b.name)
  })
}

// ---------------------------------------------------------------------------------------------
// The player page (admin_player_career)
// ---------------------------------------------------------------------------------------------

export interface CareerLine {
  match_id: string
  season_id: string
  week: number
  scheduled_at: string
  map_number: number
  mode: string | null
  map: string | null
  team_id: string
  won: boolean | null
  kills: number
  deaths: number
}
export interface CareerMatch {
  match_id: string
  season_id: string
  week: number
  stage: string
  bracket_slot: string | null
  best_of: number
  scheduled_at: string
  team_id: string
  opponent_id: string
  team_series: number | null
  opponent_series: number | null
  won: boolean | null
  mvp: boolean
}
export interface CareerTeam {
  id: string
  name: string
  tag: string
  logo_url: string | null
  season_id: string
  status: string
}
export interface CareerRoster {
  season_id: string
  team_id: string
  role: string | null
  joined_at: string | null
  left_at: string | null
  is_emergency: boolean
  is_captain: boolean
  is_co_captain: boolean
  source: 'roster' | 'import'
}
export interface CareerSeason {
  id: string
  name: string
  status: string
  starts_on: string | null
  /** One per division. */
  champion_team_ids: string[]
  champion: boolean
  rank: number | null
  ranked_of: number | null
  min_maps: number | null
}
export interface CareerPlayer {
  player_key: string
  user_id: string | null
  kind: PlayerKind
  name: string
  activision_id: string | null
  discord_username: string | null
  avatar_url: string | null
  calling_card: string | null
  aliases: string[]
  hidden_reason: string | null
}
export interface Career {
  player: CareerPlayer
  lines: CareerLine[]
  matches: CareerMatch[]
  teams: CareerTeam[]
  roster: CareerRoster[]
  seasons: CareerSeason[]
}

export interface Totals {
  maps: number
  kills: number
  deaths: number
  map_wins: number
  matches: number
  wins: number
  losses: number
  mvps: number
}

/** Lines and matches of one season (null = all-time). */
export function forSeason(c: Career, seasonId: string | null): { lines: CareerLine[]; matches: CareerMatch[] } {
  if (!seasonId) return { lines: c.lines, matches: c.matches }
  return { lines: c.lines.filter((l) => l.season_id === seasonId), matches: c.matches.filter((m) => m.season_id === seasonId) }
}

export function totalsOf(lines: readonly CareerLine[], matches: readonly CareerMatch[]): Totals {
  return {
    maps: lines.length,
    kills: lines.reduce((n, l) => n + l.kills, 0),
    deaths: lines.reduce((n, l) => n + l.deaths, 0),
    map_wins: lines.filter((l) => l.won).length,
    matches: matches.length,
    wins: matches.filter((m) => m.won === true).length,
    losses: matches.filter((m) => m.won === false).length,
    mvps: matches.filter((m) => m.mvp).length,
  }
}

export interface SeasonRow extends Totals {
  season: CareerSeason
  kd: number
  winPct: number | null
  /** K/D change from the previous season played (null for the first). */
  kdChange: number | null
  winPctChange: number | null
  teams: CareerTeam[]
}

/** One row per season played (oldest first) with the change from the season before. */
export function seasonRows(c: Career): SeasonRow[] {
  const rows: SeasonRow[] = []
  for (const season of c.seasons) {
    const { lines, matches } = forSeason(c, season.id)
    const t = totalsOf(lines, matches)
    const teamIds = new Set([...lines.map((l) => l.team_id), ...c.roster.filter((r) => r.season_id === season.id).map((r) => r.team_id)])
    const prev = [...rows].reverse().find((r) => r.maps > 0)
    const k = kd(t.kills, t.deaths)
    const winPct = t.maps ? Math.round((t.map_wins / t.maps) * 1000) / 10 : null
    rows.push({
      ...t,
      season,
      kd: k,
      winPct,
      kdChange: prev && t.maps ? Math.round((k - prev.kd) * 100) / 100 : null,
      winPctChange: prev && winPct != null && prev.winPct != null ? Math.round((winPct - prev.winPct) * 10) / 10 : null,
      teams: c.teams.filter((x) => teamIds.has(x.id)),
    })
  }
  return rows
}

export interface ChartPoint {
  label: string
  kills: number
  deaths: number
  maps: number
}

/** K/D by week (labels "W3"; "S1 W3" when several seasons are shown). */
export function weekPoints(lines: readonly CareerLine[], seasons: readonly CareerSeason[]): ChartPoint[] {
  const multi = new Set(lines.map((l) => l.season_id)).size > 1
  const order = new Map(seasons.map((s, i) => [s.id, i]))
  const groups = new Map<string, ChartPoint & { s: number; w: number }>()
  for (const l of lines) {
    const key = `${l.season_id}:${l.week}`
    const s = order.get(l.season_id) ?? 0
    const g = groups.get(key) ?? { label: multi ? `S${s + 1} W${l.week}` : `W${l.week}`, kills: 0, deaths: 0, maps: 0, s, w: l.week }
    g.kills += l.kills
    g.deaths += l.deaths
    g.maps += 1
    groups.set(key, g)
  }
  return [...groups.values()].sort((a, b) => a.s - b.s || a.w - b.w).map(({ label, kills, deaths, maps }) => ({ label, kills, deaths, maps }))
}

export interface PlottedPoint {
  x: number
  y: number
  label: string
  value: number
}

/** Points in a width × height box; y runs 0 → max(2.0, best value rounded up to .5). */
export function plotPoints(points: readonly ChartPoint[], width: number, height: number, pad = 16): { points: PlottedPoint[]; max: number } {
  const values = points.map((p) => ({ label: p.label, value: kd(p.kills, p.deaths) }))
  const max = Math.max(2, ...values.map((v) => Math.ceil(v.value * 2) / 2))
  const span = Math.max(values.length - 1, 1)
  return {
    max,
    points: values.map((v, i) => ({
      ...v,
      x: values.length === 1 ? width / 2 : pad + (i / span) * (width - pad * 2),
      y: pad + (1 - v.value / max) * (height - pad * 2),
    })),
  }
}

export interface Breakdown {
  name: string
  maps: number
  kills: number
  deaths: number
  wins: number
}

/** Per mode or per map, most played first. */
export function breakdownBy(lines: readonly CareerLine[], by: 'mode' | 'map'): Breakdown[] {
  const m = new Map<string, Breakdown>()
  for (const l of lines) {
    const name = l[by] ?? (by === 'mode' ? 'Mode' : 'Map')
    const b = m.get(name) ?? { name, maps: 0, kills: 0, deaths: 0, wins: 0 }
    b.maps += 1
    b.kills += l.kills
    b.deaths += l.deaths
    if (l.won) b.wins += 1
    m.set(name, b)
  }
  return [...m.values()].sort((a, b) => b.maps - a.maps || a.name.localeCompare(b.name))
}

export interface MatchLine extends CareerMatch {
  kills: number
  deaths: number
  maps: number
}

/** Matches with the player's own kills/deaths, newest first. */
export function matchLines(lines: readonly CareerLine[], matches: readonly CareerMatch[]): MatchLine[] {
  return matches
    .map((m) => {
      const own = lines.filter((l) => l.match_id === m.match_id)
      return { ...m, maps: own.length, kills: own.reduce((n, l) => n + l.kills, 0), deaths: own.reduce((n, l) => n + l.deaths, 0) }
    })
    .sort((a, b) => b.scheduled_at.localeCompare(a.scheduled_at))
}

export interface Records {
  mostKillsMap: CareerLine | null
  mostKillsMatch: MatchLine | null
  bestMatchKd: MatchLine | null
}

/** Career records: most kills in a map and in a match, and the best match K/D (ties: more kills, then earlier). */
export function recordsOf(lines: readonly CareerLine[], matches: readonly CareerMatch[]): Records {
  const ml = matchLines(lines, matches).filter((m) => m.maps > 0).reverse()
  const best = <T>(xs: readonly T[], better: (a: T, b: T) => boolean) => xs.reduce<T | null>((b, x) => (!b || better(x, b) ? x : b), null)
  const byTime = [...lines].sort((a, b) => a.scheduled_at.localeCompare(b.scheduled_at) || a.map_number - b.map_number)
  return {
    mostKillsMap: best(byTime, (a, b) => a.kills > b.kills),
    mostKillsMatch: best(ml, (a, b) => a.kills > b.kills),
    bestMatchKd: best(ml, (a, b) => {
      const x = kd(a.kills, a.deaths)
      const y = kd(b.kills, b.deaths)
      return x > y || (x === y && a.kills > b.kills)
    }),
  }
}

export interface TeamStint {
  season: CareerSeason
  team: CareerTeam
  maps: number
  roster: CareerRoster | null
}

/** Team and roster history: every team per season, from stats and roster spots, oldest season first. */
export function teamHistory(c: Career): TeamStint[] {
  const out: TeamStint[] = []
  for (const season of c.seasons) {
    const ids = new Set([
      ...c.lines.filter((l) => l.season_id === season.id).map((l) => l.team_id),
      ...c.roster.filter((r) => r.season_id === season.id).map((r) => r.team_id),
    ])
    for (const id of ids) {
      const team = c.teams.find((t) => t.id === id)
      if (!team) continue
      const roster = c.roster.filter((r) => r.season_id === season.id && r.team_id === id).at(-1) ?? null
      out.push({ season, team, maps: c.lines.filter((l) => l.season_id === season.id && l.team_id === id).length, roster })
    }
  }
  return out
}

/** "+0.12" / "−0.08" / "±0.00". */
export function signed(n: number, digits = 2): string {
  if (n === 0) return `±${n.toFixed(digits)}`
  return `${n > 0 ? '+' : '−'}${Math.abs(n).toFixed(digits)}`
}
