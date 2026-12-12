import { describe, expect, it } from 'vitest'
import { importedMatches, importedStatLine, linkConsequence } from '../importedPlayers'

const row = {
  name: 'Reapwhatusow',
  activisionId: 'Reap#123',
  userId: null as string | null,
  userName: null as string | null,
  note: null as string | null,
  team: { name: 'Carolina Reapers Academy', tag: 'CRA' },
}

describe('importedMatches', () => {
  it('filters by status', () => {
    expect(importedMatches(row, 'waiting', '')).toBe(true)
    expect(importedMatches(row, 'linked', '')).toBe(false)
    expect(importedMatches({ ...row, userId: 'u' }, 'linked', '')).toBe(true)
    expect(importedMatches(row, 'flagged', '')).toBe(false)
    expect(importedMatches({ ...row, note: 'Maybe the same person' }, 'flagged', '')).toBe(true)
  })
  it('finds players added by name on a stat sheet', () => {
    const added = { ...row, team: null, addedByName: true, playedTag: 'JKRZ' }
    expect(importedMatches(added, 'added', '')).toBe(true)
    expect(importedMatches(row, 'added', '')).toBe(false)
    expect(importedMatches(added, '', 'jkrz')).toBe(true)
  })
  it('searches name, Activision ID, account and team', () => {
    expect(importedMatches(row, '', 'reap')).toBe(true)
    expect(importedMatches(row, '', 'cra')).toBe(true)
    expect(importedMatches(row, '', '#123')).toBe(true)
    expect(importedMatches({ ...row, userName: 'jake' }, '', 'JAKE')).toBe(true)
    expect(importedMatches(row, '', 'zzz')).toBe(false)
  })
})

describe('importedStatLine', () => {
  it('formats maps, kills–deaths and K/D', () => {
    expect(importedStatLine(11, 260, 209)).toBe('11 maps · 260–209 · 1.24 K/D')
    expect(importedStatLine(1, 10, 0)).toBe('1 map · 10–0 · 10.00 K/D')
    expect(importedStatLine(0, 0, 0)).toBe('No stats')
  })
})

describe('linkConsequence', () => {
  const team = { name: 'Saints', status: 'approved', hasCaptain: false }
  it('mentions the roster spot and the captaincy', () => {
    expect(linkConsequence({ name: 'Face', role: 'starter', isCaptain: true, team }, 'face#1')).toBe(
      'face#1 gets the stats of Face. They join Saints as a starter. They become captain of Saints.',
    )
  })
  it('skips the roster for removed teams and teamless players', () => {
    expect(linkConsequence({ name: 'Rome', role: null, isCaptain: false, team: null }, 'x')).toBe('x gets the stats of Rome.')
    expect(linkConsequence({ name: 'Rico', role: 'sub', isCaptain: false, team: { ...team, status: 'removed' } }, 'x')).toBe('x gets the stats of Rico.')
  })
})
