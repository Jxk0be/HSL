/** Most blades in one row of the home page's team lineup. */
export const LINEUP_ROW = 8

/** Splits a lineup into even rows (9 → 5 + 4, never 8 + 1), so the last row's blades aren't giant. */
export function lineupRows<T>(items: readonly T[], max = LINEUP_ROW): T[][] {
  const count = Math.ceil(items.length / max)
  const rows: T[][] = []
  let from = 0
  for (let i = 0; i < count; i++) {
    const size = Math.ceil((items.length - from) / (count - i))
    rows.push(items.slice(from, from + size))
    from += size
  }
  return rows
}
