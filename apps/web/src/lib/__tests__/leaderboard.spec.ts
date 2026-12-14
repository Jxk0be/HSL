import { describe, expect, it } from 'vitest'
import { boardTeams, filterRows, firstRows, formatKd, formatWinPct, minMapsToRank, playerLink, rankMap, sortRows, splitRanked, statOf, statText, topBy, type LeaderboardRow } from '../leaderboard'

const row = (over: Partial<LeaderboardRow>): LeaderboardRow => ({
  player_key: 'u',
  user_id: 'u',
  name: 'Player',
  avatar_url: null,
  team_id: null,
  team_name: null,
  team_tag: null,
  team_logo_url: null,
  maps_played: 1,
  kills: 10,
  deaths: 10,
  kd: 1,
  map_wins: 0,
  win_pct: 0,
  incomplete: false,
  incomplete_reason: null,
  ...over,
})

const rows = [
  row({ player_key: 'a', user_id: 'a', name: 'Face', team_id: 't1', team_tag: 'SNT', team_name: 'Saints', kills: 174, kd: 2.23, win_pct: 60 }),
  row({ player_key: 'b', user_id: 'b', name: 'recursion', kills: 88, kd: 4.63, maps_played: 2, win_pct: 50 }),
  row({ player_key: 'c', user_id: 'c', name: 'Kee', team_id: 't2', team_tag: 'ELO', team_name: 'Elo', kills: 146, kd: 1.27, win_pct: 75 }),
  // Not signed in yet: no profile id.
  row({ player_key: 'm:x', user_id: null, name: 'Guest', team_id: 't2', team_tag: 'ELO', team_name: 'Elo', kills: 40, kd: 1.27, win_pct: 75 }),
]

describe('filterRows', () => {
  it('filters by team, no team and name or tag', () => {
    expect(filterRows(rows, { team: 'all', search: '' })).toHaveLength(4)
    expect(filterRows(rows, { team: 't1', search: '' }).map((r) => r.player_key)).toEqual(['a'])
    expect(filterRows(rows, { team: 'free', search: '' }).map((r) => r.player_key)).toEqual(['b'])
    expect(filterRows(rows, { team: 'all', search: ' KE ' }).map((r) => r.player_key)).toEqual(['c'])
    expect(filterRows(rows, { team: 'all', search: 'elo' }).map((r) => r.player_key)).toEqual(['c', 'm:x'])
  })
})

describe('topBy', () => {
  it('ranks everyone with a value, ties by kills', () => {
    expect(topBy(rows, 'kd', 3).map((r) => r.player_key)).toEqual(['b', 'a', 'c'])
    expect(topBy(rows, 'kills', 2).map((r) => r.player_key)).toEqual(['a', 'c'])
    expect(topBy(rows, 'win_pct', 2).map((r) => r.player_key)).toEqual(['c', 'm:x'])
  })
  it('leaves out players with no maps yet', () => {
    expect(topBy([...rows, row({ player_key: 'z', maps_played: 0, kd: 0 })], 'kd', 10).some((r) => r.player_key === 'z')).toBe(false)
  })
})

describe('minimum maps to be ranked', () => {
  const withMost = (n: number) => [row({ player_key: 'lead', maps_played: n }), row({ player_key: 'one', maps_played: 1, kd: 9 })]
  it('is half the most maps played, rounded up, at most 5', () => {
    expect(minMapsToRank(withMost(3))).toBe(2)
    expect(minMapsToRank(withMost(6))).toBe(3)
    expect(minMapsToRank(withMost(9))).toBe(5)
    expect(minMapsToRank(withMost(30))).toBe(5)
    expect(minMapsToRank([])).toBe(1)
  })
  it('splits the board and keeps one-map players off the top lists', () => {
    const r = withMost(6)
    expect(splitRanked(r, minMapsToRank(r)).unranked.map((x) => x.player_key)).toEqual(['one'])
    expect(topBy(r, 'kd', 5).map((x) => x.player_key)).toEqual(['lead'])
  })
  it('always ranks players with 5+ maps', () => {
    const r = [row({ player_key: 'lead', maps_played: 16 }), row({ player_key: 'five', maps_played: 5 })]
    expect(splitRanked(r, minMapsToRank(r)).ranked).toHaveLength(2)
  })
})

describe('helpers', () => {
  it('lists the teams on the board by tag', () => {
    expect(boardTeams(rows).map((t) => t.tag)).toEqual(['ELO', 'SNT'])
  })
  it('formats K/D and win %', () => {
    expect(formatKd(null)).toBe('—')
    expect(formatKd(4.6)).toBe('4.60')
    expect(formatWinPct(66.7)).toBe('66.7%')
    expect(formatWinPct(100)).toBe('100.0%')
  })
  it('links only registered players', () => {
    expect(playerLink(rows[0]!)).toBe('/players/a')
    expect(playerLink(rows[3]!)).toBeNull()
  })
})

describe('sortRows', () => {
  it('sorts by K/D then kills by default', () => {
    const tied = [row({ player_key: 'x', kd: 1.5, kills: 10 }), row({ player_key: 'y', kd: 1.5, kills: 30 }), row({ player_key: 'z', kd: 2, kills: 5 })]
    expect(sortRows(tied, null).map((r) => r.player_key)).toEqual(['z', 'y', 'x'])
  })
  it('sorts text columns A to Z when ascending', () => {
    expect(sortRows(rows, { key: 'name', dir: 'asc' }).map((r) => r.name)).toEqual(['Face', 'Guest', 'Kee', 'recursion'])
    expect(sortRows(rows, { key: 'kills', dir: 'asc' }).map((r) => r.player_key)).toEqual(['m:x', 'b', 'c', 'a'])
  })
})

describe('ranks', () => {
  const list = [row({ player_key: 'x', user_id: 'x', kd: 1, kills: 30 }), row({ player_key: 'y', user_id: 'y', kd: 2, kills: 10 }), row({ player_key: 'z', user_id: 'z', kd: 1.5, kills: 20 })]
  it('gives each player their place in a stat', () => {
    expect([...rankMap(list, 'kd')]).toEqual([['y', 1], ['z', 2], ['x', 3]])
    expect(rankMap(list, 'kills').get('x')).toBe(1)
  })
  it('keeps the viewer in a shortened list', () => {
    expect(firstRows(list, 1, 'z').map((r) => r.player_key)).toEqual(['x', 'z'])
    expect(firstRows(list, 2).map((r) => r.player_key)).toEqual(['x', 'y'])
  })
  it('ranks by K/D when the sort is not a stat', () => {
    expect(statOf('name')).toBe('kd')
    expect(statOf('kills')).toBe('kills')
    expect(statText(list[0]!, 'kills')).toBe('30')
    expect(statText(list[0]!, 'kd')).toBe('1.00')
  })
})
