/**
 * Player leaderboard helpers. Rows come from the season_leaderboard() database function: one row
 * per player with caster stats in the season's confirmed, non-preseason matches (registered or
 * not). Players are ranked only once they've played enough maps (minMapsToRank); the rest are
 * listed apart as "not ranked yet".
 */
export interface LeaderboardRow extends Record<string, unknown> {
  /** Profile id when registered, otherwise an opaque key (never a Discord id). */
  player_key: string
  /** Null for players who haven't signed in yet (no profile page). */
  user_id: string | null
  /** Activision ID when registered, else the Discord server display name. */
  name: string
  avatar_url: string | null
  /** The team they played the most maps for this season. */
  team_id: string | null
  team_name: string | null
  team_tag: string | null
  team_logo_url: string | null
  maps_played: number
  kills: number
  deaths: number
  /** Kills per death (kills when deaths are 0). */
  kd: number
  map_wins: number
  /** Maps their side won ÷ maps played, 0–100 with one decimal. */
  win_pct: number
  incomplete: boolean
  incomplete_reason: string | null
  /** Equipped calling card id, or null. */
  calling_card?: string | null
}

export type LeaderboardKey = 'kd' | 'kills' | 'win_pct'

/** Players with this many maps are always ranked, however many maps the leader has played. */
export const ALWAYS_RANKED_MAPS = 5

/**
 * Maps a player needs to be ranked: half the most maps anyone on the board has played, rounded up
 * (3 → 2, 6 → 3), but never more than ALWAYS_RANKED_MAPS. Pass the whole season's rows, not a
 * filtered view, so the bar doesn't move with the filters.
 */
export function minMapsToRank(rows: readonly LeaderboardRow[]): number {
  const most = rows.reduce((n, r) => Math.max(n, r.maps_played), 0)
  return Math.max(1, Math.min(ALWAYS_RANKED_MAPS, Math.ceil(most / 2)))
}

/** Ranked players (enough maps) and the rest, in the order given. */
export function splitRanked(rows: readonly LeaderboardRow[], min: number): { ranked: LeaderboardRow[]; unranked: LeaderboardRow[] } {
  return { ranked: rows.filter((r) => r.maps_played >= min), unranked: rows.filter((r) => r.maps_played < min) }
}

/** "all", "free" (no team) or a team id. */
export type LeaderboardTeamFilter = string

export function filterRows(rows: readonly LeaderboardRow[], opts: { team: LeaderboardTeamFilter; search: string }): LeaderboardRow[] {
  const q = opts.search.trim().toLowerCase()
  return rows.filter((r) => {
    if (opts.team === 'free' && r.team_id) return false
    if (opts.team !== 'all' && opts.team !== 'free' && r.team_id !== opts.team) return false
    if (q && !r.name.toLowerCase().includes(q) && !(r.team_tag ?? '').toLowerCase().includes(q)) return false
    return true
  })
}

/** Top ranked players for one stat (too few maps or no value: left out). Pass the whole season's rows. */
export function topBy(rows: readonly LeaderboardRow[], key: LeaderboardKey, limit: number): LeaderboardRow[] {
  const min = minMapsToRank(rows)
  return rows
    .filter((r) => r.maps_played >= min && r[key] != null)
    .sort((a, b) => (b[key] as number) - (a[key] as number) || b.kills - a.kills)
    .slice(0, limit)
}

/** Teams that appear on the board, for the filter (sorted by tag). */
export function boardTeams(rows: readonly LeaderboardRow[]): { id: string; tag: string; name: string }[] {
  const seen = new Map<string, { id: string; tag: string; name: string }>()
  for (const r of rows) {
    if (r.team_id && !seen.has(r.team_id)) seen.set(r.team_id, { id: r.team_id, tag: r.team_tag ?? '', name: r.team_name ?? '' })
  }
  return [...seen.values()].sort((a, b) => a.tag.localeCompare(b.tag))
}

export const formatKd = (kd: number | null) => (kd == null ? '—' : Number(kd).toFixed(2))
/** "66.7%" (win_pct is already a percentage). */
export const formatWinPct = (pct: number | null) => (pct == null ? '—' : `${Number(pct).toFixed(1)}%`)

/** Profile link for a row, or null for players who haven't signed in. */
export const playerLink = (r: { user_id: string | null }) => (r.user_id ? `/players/${r.user_id}` : null)

/**
 * Sort the board by a column (numbers or text); ties fall back to K/D then kills, both high first.
 * Used for the table, the phone list and the podium so they always agree.
 */
export function sortRows(rows: readonly LeaderboardRow[], sort: { key: string; dir: 'asc' | 'desc' } | null): LeaderboardRow[] {
  const key = sort?.key ?? 'kd'
  const sign = sort?.dir === 'asc' ? 1 : -1
  const tie = (a: LeaderboardRow, b: LeaderboardRow) => Number(b.kd) - Number(a.kd) || b.kills - a.kills || a.name.localeCompare(b.name)
  return [...rows].sort((a, b) => {
    const av = a[key]
    const bv = b[key]
    if (typeof av === 'string' || typeof bv === 'string') {
      return (String(av ?? '').localeCompare(String(bv ?? ''), undefined, { sensitivity: 'base' }) * sign) || tie(a, b)
    }
    return (Number(av ?? 0) - Number(bv ?? 0)) * sign || tie(a, b)
  })
}

/** The stats the board can be ranked by, in column order. */
export const STATS = [
  { value: 'kd', label: 'K/D' },
  { value: 'kills', label: 'Kills' },
  { value: 'deaths', label: 'Deaths' },
  { value: 'win_pct', label: 'Win %' },
  { value: 'maps_played', label: 'Maps' },
] as const
export type StatKey = (typeof STATS)[number]['value']
/** The stat a sort ranks by: sorting by name or team still ranks by K/D. */
export const statOf = (key: string | undefined): StatKey => STATS.find((s) => s.value === key)?.value ?? 'kd'

export function statText(r: LeaderboardRow, key: StatKey): string {
  return key === 'kd' ? formatKd(r.kd) : key === 'win_pct' ? formatWinPct(r.win_pct) : String(r[key])
}

/** Everyone's place in a stat, highest first. Pass all ranked players, not a filtered view. */
export function rankMap(ranked: readonly LeaderboardRow[], key: StatKey): Map<string, number> {
  return new Map(sortRows(ranked, { key, dir: 'desc' }).map((r, i) => [r.player_key, i + 1]))
}

/** The first `limit` rows, plus the viewer's own row when it's further down. */
export function firstRows(rows: readonly LeaderboardRow[], limit: number, me?: string | null): LeaderboardRow[] {
  return rows.filter((r, i) => i < limit || (me != null && r.user_id === me))
}
