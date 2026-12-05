/** Column sorting for the 8s leaderboard on /8s. The server order (Elo, then win %, games) is the default and the tie-break. */

export type EightsSortKey = 'name' | 'rating' | 'win_pct' | 'wl'
export interface EightsSort {
  key: EightsSortKey
  dir: 'asc' | 'desc'
}

export const DEFAULT_EIGHTS_SORT: EightsSort = { key: 'rating', dir: 'desc' }

interface Row {
  user_id: string
  name: string
  rating: number
  win_pct: number
  wins: number
  losses: number
}

/** Ascending comparison for a column. W–L = most wins, then fewest losses. */
function compare(a: Row, b: Row, key: EightsSortKey): number {
  switch (key) {
    case 'name':
      return a.name.localeCompare(b.name, undefined, { sensitivity: 'base' })
    case 'rating':
      return a.rating - b.rating
    case 'win_pct':
      return a.win_pct - b.win_pct
    case 'wl':
      return a.wins - b.wins || b.losses - a.losses
  }
}

/** Sorted copy; rows equal on the column keep the server's order. */
export function sortEightsRows<T extends Row>(rows: readonly T[], sort: EightsSort): T[] {
  const order = new Map(rows.map((r, i) => [r.user_id, i]))
  const sign = sort.dir === 'asc' ? 1 : -1
  return [...rows].sort((a, b) => sign * compare(a, b, sort.key) || order.get(a.user_id)! - order.get(b.user_id)!)
}

/** Clicking a header: same column flips, a new one starts at its natural direction (names A–Z, numbers high first). */
export function nextEightsSort(current: EightsSort, key: EightsSortKey): EightsSort {
  if (current.key === key) return { key, dir: current.dir === 'asc' ? 'desc' : 'asc' }
  return { key, dir: key === 'name' ? 'asc' : 'desc' }
}
