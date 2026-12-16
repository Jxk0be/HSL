import { describe, expect, it } from 'vitest'
import { matchScore, partialDistance, searchSite, type SearchPlayer, type SearchTeam } from '../siteSearch'

const team = (name: string, tag: string, pastSeason: string | null = null): SearchTeam => ({ id: tag + (pastSeason ?? ''), name, tag, logoUrl: null, seasonId: 's1', pastSeason })
const player = (activisionId: string, discordUsername: string | null = null, t: SearchTeam | null = null): SearchPlayer => ({
  id: activisionId,
  name: discordUsername ?? activisionId,
  discordUsername,
  activisionId,
  avatarUrl: null,
  callingCard: null,
  team: t,
})
const cra = team('Carolina Reapers Academy', 'CRA')
const evap = team('ELO Evaporators', 'EVAP')
const index = {
  teams: [cra, evap],
  players: [player('PoPz#3455232', 'popz.ttv', evap), player('cowboy27#8440967', 'jake_s', cra), player('Xx_Reaper_xX#1112223', null)],
}
const find = (q: string) => {
  const r = searchSite(q, index)
  return { teams: r.teams.map((t) => t.tag), players: r.players.map((p) => p.id) }
}

describe('matchScore', () => {
  it('ranks closer matches higher', () => {
    const s = ['popz', 'pop', 'opz', 'popx'].map((q) => matchScore(q, 'Popz'))
    expect(s).toEqual([...s].sort((a, b) => b - a))
    expect(s[0]).toBe(100)
    expect(s[3]).toBeGreaterThan(0)
  })
  it('keeps short queries strict', () => {
    expect(matchScore('z', 'Popz')).toBe(0)
    expect(matchScore('abc', 'abd')).toBe(0)
    expect(matchScore('#', 'Popz')).toBe(0)
    expect(matchScore('', 'Popz')).toBe(0)
  })
  it('counts swapped letters as one typo', () => {
    expect(partialDistance('cowbyo', 'cowboy27')).toBe(1)
  })
})

describe('searchSite', () => {
  it('finds players by Activision ID, its number, or Discord name', () => {
    expect(find('PoPz#3455232').players).toEqual(['PoPz#3455232'])
    expect(find('8440967').players).toEqual(['cowboy27#8440967'])
    expect(find('Jake S').players).toEqual(['cowboy27#8440967'])
  })
  it('forgives typos, lookalike digits, symbols and fancy letters', () => {
    expect(find('cowbyo').players).toEqual(['cowboy27#8440967'])
    expect(find('p0pz').players).toEqual(['PoPz#3455232'])
    expect(find('xxreaper').players).toEqual(['Xx_Reaper_xX#1112223'])
    expect(find('𝗣𝗼𝗽𝘇').players).toEqual(['PoPz#3455232'])
    expect(find('evaperators').teams).toEqual(['EVAP'])
  })
  it('finds teams by tag or words in any order, with their players after name matches', () => {
    expect(find('cra').teams).toEqual(['CRA'])
    expect(find('academy carolina').teams).toEqual(['CRA'])
    expect(find('reaper')).toEqual({ teams: ['CRA'], players: ['Xx_Reaper_xX#1112223', 'cowboy27#8440967'] })
  })
  it('finds nothing for nonsense, and puts the running season first', () => {
    expect(find('qqqqqq')).toEqual({ teams: [], players: [] })
    const two = { teams: [team('Saints', 'SNT', 'Season 1'), team('Saints', 'SNT')], players: [] }
    expect(searchSite('saints', two).teams.map((t) => t.pastSeason)).toEqual([null, 'Season 1'])
  })
})
