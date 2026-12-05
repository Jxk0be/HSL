import { describe, expect, it } from 'vitest'
import { DEFAULT_EIGHTS_SORT, nextEightsSort, sortEightsRows } from '../eightsLeaderboard'

const r = (user_id: string, name: string, rating: number, win_pct: number, wins: number, losses: number) => ({
  user_id,
  name,
  rating,
  win_pct,
  wins,
  losses,
})
// Server order: Elo, then win %.
const rows = [r('a', 'cowboy', 1072, 100, 3, 0), r('b', 'face', 1069, 80, 4, 1), r('c', 'Achilles', 979, 40, 2, 3), r('d', 'oki', 883, 0, 0, 5)]
const ids = (xs: { user_id: string }[]) => xs.map((x) => x.user_id)

describe('8s leaderboard sorting', () => {
  it('defaults to Elo, high first', () => {
    expect(ids(sortEightsRows(rows, DEFAULT_EIGHTS_SORT))).toEqual(['a', 'b', 'c', 'd'])
    expect(ids(sortEightsRows(rows, { key: 'rating', dir: 'asc' }))).toEqual(['d', 'c', 'b', 'a'])
  })

  it('sorts names A–Z ignoring case', () => {
    expect(ids(sortEightsRows(rows, { key: 'name', dir: 'asc' }))).toEqual(['c', 'a', 'b', 'd'])
  })

  it('sorts W–L by wins, then fewest losses, keeping server order on ties', () => {
    const tied = [...rows, r('e', 'zed', 900, 75, 3, 1)]
    expect(ids(sortEightsRows(tied, { key: 'wl', dir: 'desc' }))).toEqual(['b', 'a', 'e', 'c', 'd'])
    expect(ids(sortEightsRows([r('x', 'x', 1, 50, 1, 1), r('y', 'y', 2, 50, 1, 1)], { key: 'win_pct', dir: 'desc' }))).toEqual(['x', 'y'])
  })

  it('flips the same column and starts new ones in their natural direction', () => {
    expect(nextEightsSort(DEFAULT_EIGHTS_SORT, 'rating')).toEqual({ key: 'rating', dir: 'asc' })
    expect(nextEightsSort(DEFAULT_EIGHTS_SORT, 'name')).toEqual({ key: 'name', dir: 'asc' })
    expect(nextEightsSort(DEFAULT_EIGHTS_SORT, 'win_pct')).toEqual({ key: 'win_pct', dir: 'desc' })
  })
})
