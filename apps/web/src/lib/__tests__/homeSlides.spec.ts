import { describe, expect, it } from 'vitest'
import { heroSlides, shortSeason, type HeroFacts } from '../homeSlides'

const champion = { season_name: 'Season 1', team_name: 'EVAP Esports', opponent_name: 'Saints', champion_series: 4, opponent_series: 0 }
const facts: HeroFacts = { season: { name: 'HSL: Season 2', status: 'signups' }, champion, freeAgents: 71, recruiting: 4, settled: false }
const slide = (f: Partial<HeroFacts>, key: string) => heroSlides({ ...facts, ...f }).find((s) => s.key === key)

describe('heroSlides', () => {
  it('leads with the season and says where it is', () => {
    expect(heroSlides(facts)[0]!.title).toEqual(['Season 2', 'signups are open'])
    expect(slide({ season: { name: 'HSL: Season 2', status: 'regular' } }, 'season')!.title).toEqual(['Season 2', 'is being played'])
    expect(slide({ season: null }, 'season')!.title[0]).toBe('The next season')
  })
  it('never says signups are open once the season has started', () => {
    for (const status of ['regular', 'playoffs']) {
      expect(JSON.stringify(slide({ season: { name: 'Season 2', status } }, 'season'))).not.toMatch(/signups/)
    }
  })
  it('uses real numbers, and leaves out the ones that are zero', () => {
    expect(slide({}, 'agents')!.body).toContain('71 players are on the free agent list and 4 teams are recruiting right now.')
    expect(slide({ freeAgents: 1, recruiting: 0 }, 'agents')!.body).toMatch(/^1 player is on the free agent list\. Say/)
    expect(slide({ freeAgents: 0, recruiting: 0 }, 'agents')!.body).toMatch(/^Say what you play/)
  })
  it('drops the champions slide until there is a champion', () => {
    expect(slide({}, 'champions')!.title).toEqual(['EVAP Esports', 'won Season 1'])
    expect(heroSlides({ ...facts, champion: null }).map((s) => s.key)).toEqual(['season', 'agents', 'eights'])
  })
  it('sends members with a team to their dashboard, others to find one', () => {
    expect(slide({ settled: true }, 'season')!.member.to).toBe('/dashboard')
    expect(slide({}, 'season')!.member.to).toBe('/free-agents')
  })
  it('shortens only the league prefix', () => {
    expect(shortSeason('HSL: Season 2')).toBe('Season 2')
    expect(shortSeason('Season 1')).toBe('Season 1')
  })
})
