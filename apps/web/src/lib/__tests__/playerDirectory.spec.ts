import { describe, expect, it } from 'vitest'
import { listPlayers, type DirectoryFilter, type DirectorySort, type PlayerFacts } from '../playerDirectory'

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
