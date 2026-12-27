import { describe, expect, it } from 'vitest'
import { lineupRows } from '../lineup'

const sizes = (n: number) => lineupRows(Array.from({ length: n }, (_, i) => i)).map((r) => r.length)

describe('lineupRows', () => {
  it('keeps up to eight in one row and splits more evenly', () => {
    expect(sizes(0)).toEqual([])
    expect(sizes(3)).toEqual([3])
    expect(sizes(8)).toEqual([8])
    expect(sizes(9)).toEqual([5, 4])
    expect(sizes(17)).toEqual([6, 6, 5])
  })
  it('keeps the order', () => {
    expect(lineupRows([1, 2, 3], 2)).toEqual([[1, 2], [3]])
  })
})
