import { describe, expect, it } from 'vitest'
import { listPlayers, rankChoices, type DirectoryFilter, type DirectorySort, type PlayerFacts } from '../playerDirectory'

const player = (id: string, over: { team?: string; isFreeAgent?: boolean } = {}) => ({
  id,
  name: id,
  discordUsername: null,
  activisionId: `${id}#1234567`,
  isFreeAgent: over.isFreeAgent ?? false,
  team: over.team ? { name: over.team, tag: over.team.slice(0, 3) } : null,
})
const facts = (level: number, kd?: number, maps = 10): PlayerFacts => ({ rank: null, level, season: kd === undefined ? null : { kd, maps } })

const players = [player('zed', { team: 'Saints' }), player('amy', { isFreeAgent: true }), player('Bob', { team: 'Reapers' }), player('kit')]
const known = new Map([
  ['zed', facts(3, 1.2)],
  ['amy', facts(9, 2.5, 1)],
  ['Bob', facts(3, 1.6)],
])
const ids = (search: string, filter: DirectoryFilter = 'all', sort: DirectorySort = 'name') =>
  listPlayers(players, known, { search, filter, sort, minMaps: 5 }).map((p) => p.id)

describe('listPlayers', () => {
  it('filters by team and free agent', () => {
    expect(ids('')).toEqual(['amy', 'Bob', 'kit', 'zed'])
    expect(ids('', 'team')).toEqual(['Bob', 'zed'])
    // kit has no team but isn't listed as a free agent.
    expect(ids('', 'free')).toEqual(['amy'])
  })
  it('sorts by level, ties by name', () => {
    expect(ids('', 'all', 'level')).toEqual(['amy', 'Bob', 'zed', 'kit'])
  })
  it('keeps players with few maps below the ones with enough, and no stats last', () => {
    expect(ids('', 'all', 'kd')).toEqual(['Bob', 'zed', 'amy', 'kit'])
  })
  it('finds names and teams, inside the filter', () => {
    expect(ids('bob')).toEqual(['Bob'])
    expect(ids('saints')).toEqual(['zed'])
    expect(ids('saints', 'free')).toEqual([])
  })
})

describe('rank filter', () => {
  const ranked = new Map([
    ['zed', { ...facts(3), rank: 'gold' as const }],
    ['amy', { ...facts(9), rank: 'crimson_2' as const }],
    ['Bob', { ...facts(3), rank: 'gold' as const }],
  ])
  const pick = (rank: Parameters<typeof listPlayers>[2]['rank'], search = '') =>
    listPlayers(players, ranked, { search, filter: 'all', rank, sort: 'name', minMaps: 5 }).map((p) => p.id)
  it('keeps one rank, also in a search', () => {
    expect(pick('gold')).toEqual(['Bob', 'zed'])
    expect(pick('gold', 'amy')).toEqual([])
    expect(pick('none')).toEqual(['kit'])
    expect(pick('')).toHaveLength(4)
  })
  it('lists only the ranks people have, lowest first, with counts', () => {
    expect(rankChoices(players, ranked).map((r) => r.label)).toEqual(['Any rank', 'Gold (2)', 'Crimson 2 (1)', 'No rank set (1)'])
  })
})
