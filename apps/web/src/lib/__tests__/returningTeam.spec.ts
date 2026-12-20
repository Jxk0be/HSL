import { describe, expect, it } from 'vitest'
import { bringBackMessage, defaultPicks, failedInvites, type ReturningPlayer, type ReturningTeam } from '@/lib/returningTeam'

const player = (id: string, over: Partial<ReturningPlayer> = {}): ReturningPlayer => ({
  id, name: id, avatar_url: null, role: 'starter', is_captain: false, is_co_captain: false, problem: null, needs_profile: false, ...over,
})
const team = (players: ReturningPlayer[]): ReturningTeam => ({
  id: 't', name: 'Saints', tag: 'SNT', description: null, logo_url: null, banner_url: null, from_season: 'Season 1',
  captain: 'a', wait_until: null, was_manager: false, players,
})

describe('returning team', () => {
  it('ticks everyone who can be invited, an unfinished profile included', () => {
    expect(defaultPicks(team([player('a'), player('b', { problem: 'Already on Wolves' }), player('c', { needs_profile: true })]))).toEqual(['a', 'c'])
  })
  it('says how many invites went out', () => {
    expect(bringBackMessage('Saints', { team_id: 'x', invited: 1, failed: [] })).toContain('1 invite sent.')
    expect(bringBackMessage('Saints', { team_id: 'x', invited: 3, failed: [] })).toContain('3 invites sent.')
    expect(bringBackMessage('Saints', { team_id: 'x', invited: 0, failed: [] })).toContain('Invite your players')
  })
  it('names the players who were not invited and why', () => {
    expect(failedInvites({ team_id: 'x', invited: 0, failed: [] })).toBeNull()
    expect(failedInvites({ team_id: 'x', invited: 0, failed: [{ name: 'jo', message: 'This player is banned' }, { name: 'al', message: 'No spot.' }] }))
      .toBe('Not invited: jo (This player is banned), al (No spot).')
  })
})
