/**
 * Player leaderboard helpers. Rows come from the season_leaderboard() database function: one row
 * per player with caster stats in the season's confirmed, non-preseason matches (registered or
 * not). There is no minimum-maps rule: every player is ranked on what they've played.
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

/** Top players for one stat (players without a value are left out). */
export function topBy(rows: readonly LeaderboardRow[], key: LeaderboardKey, limit: number): LeaderboardRow[] {
  return rows
    .filter((r) => r.maps_played > 0 && r[key] != null)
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
