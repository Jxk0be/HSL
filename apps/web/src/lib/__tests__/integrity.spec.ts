import { describe, expect, it } from 'vitest'
import { filterHistory, historyOutcome, directionLabel, discordProfileUrl, kdOf, rankLabel, restrictConsequences, winPctOf } from '../integrity'

describe('integrity helpers', () => {
  it('labels the direction with the division', () => {
    expect(directionLabel('high', 'Premier')).toBe('Far above the Premier division')
    expect(directionLabel('low', null)).toBe('Far below their division')
  })

  it('formats K/D and win %', () => {
    expect(kdOf(30, 0)).toBe('30.00')
    expect(kdOf(30, 20)).toBe('1.50')
    expect(winPctOf(3, 4)).toBe('75%')
    expect(winPctOf(0, 0)).toBe('0%')
  })

  it('labels ranks', () => {
    expect(rankLabel('top250')).toBe('Top 250')
    expect(rankLabel('crimson')).toBe('Crimson')
    expect(rankLabel(null)).toBe('Not set')
  })

  it('only links numeric Discord ids', () => {
    expect(discordProfileUrl('123456789012345678')).toBe('https://discord.com/users/123456789012345678')
    expect(discordProfileUrl('abc')).toBeNull()
    expect(discordProfileUrl(null)).toBeNull()
  })

  it('explains what a restriction does', () => {
    const captain = restrictConsequences({ team: { name: 'Night Owls', captain: true, co_captain: false } })
    expect(captain[0]).toContain('Night Owls')
    expect(captain.some((l) => l.includes('co-captain takes over'))).toBe(true)
    const none = restrictConsequences({ team: null })
    expect(none[0]).toBe("They aren't on a team right now.")
    expect(none.at(-1)).toContain("isn't messaged")
  })

  it('filters the history by outcome and search', () => {
    const row = (status: 'valid' | 'restricted', lifted: string | null, name: string) => ({
      status,
      lifted_at: lifted,
      season: 'Season 2',
      team: { name: 'Night Owls', tag: 'NO' },
      player: { discord_username: name, activision_id: `${name}#1` },
    })
    const rows = [row('valid', null, 'amy'), row('restricted', null, 'bo'), row('restricted', '2026-12-09', 'cy')]
    expect(rows.map(historyOutcome)).toEqual(['valid', 'restricted', 'lifted'])
    expect(filterHistory(rows, 'restricted', '').map((r) => r.player.discord_username)).toEqual(['bo'])
    expect(filterHistory(rows, 'all', 'CY#').length).toBe(1)
    expect(filterHistory(rows, 'all', 'night owls').length).toBe(3)
    expect(filterHistory(rows, 'valid', 'bo').length).toBe(0)
  })
})
