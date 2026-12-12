/**
 * Client-side sorting for hand-built stat tables (UiTable has its own). A column is a key plus a
 * value getter; numbers sort high first on the first click, text A to Z. Empty values go last
 * either way, and ties keep the incoming order (so the server's order breaks ties).
 */
export type SortDir = 'asc' | 'desc'
export interface SortState<K extends string = string> {
  key: K
  dir: SortDir
}
export type SortValue = number | string | null | undefined
export type SortGetters<T, K extends string> = Record<K, (row: T) => SortValue>

/** The sort after clicking a column: a new column starts high-first for numbers, A–Z for text. */
export function nextSort<K extends string>(current: SortState<K> | null | undefined, key: K, numeric: boolean): SortState<K> {
  if (current?.key !== key) return { key, dir: numeric ? 'desc' : 'asc' }
  return { key, dir: current.dir === 'asc' ? 'desc' : 'asc' }
}

export function sortRows<T, K extends string>(rows: readonly T[], sort: SortState<K> | null, getters: SortGetters<T, K>): T[] {
  if (!sort) return [...rows]
  const get = getters[sort.key]
  const factor = sort.dir === 'asc' ? 1 : -1
  return rows
    .map((row, i) => ({ row, i, v: get(row) }))
    .sort((a, b) => {
      const an = a.v == null || a.v === ''
      const bn = b.v == null || b.v === ''
      if (an || bn) return an === bn ? a.i - b.i : an ? 1 : -1
      const c =
        typeof a.v === 'number' && typeof b.v === 'number'
          ? a.v - b.v
          : String(a.v).localeCompare(String(b.v), undefined, { sensitivity: 'base', numeric: true })
      return c === 0 ? a.i - b.i : c * factor
    })
    .map((x) => x.row)
}

/** aria-sort for a header cell. */
export function ariaSort(sort: SortState | null | undefined, key: string): 'ascending' | 'descending' | 'none' {
  if (sort?.key !== key) return 'none'
  return sort.dir === 'asc' ? 'ascending' : 'descending'
}

/** K/D the way the site shows it: deaths 0 counts as kills. */
export const kdValue = (kills: number, deaths: number) => (deaths === 0 ? kills : kills / deaths)
