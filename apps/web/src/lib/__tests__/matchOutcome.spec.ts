import { describe, expect, it } from 'vitest'
import { teamOutcome } from '../matchOutcome'

const base = { home: { id: 'h' }, away: { id: 'a' }, doubleForfeit: false }

describe('teamOutcome', () => {
  it('shows win or loss for the given team', () => {
    expect(teamOutcome({ ...base, status: 'confirmed', winnerTeamId: 'h' }, 'h')).toEqual({ won: true, label: 'Win' })
    expect(teamOutcome({ ...base, status: 'confirmed', winnerTeamId: 'h' }, 'a')).toEqual({ won: false, label: 'Loss' })
  })
  it('notes forfeits', () => {
    expect(teamOutcome({ ...base, status: 'forfeit', winnerTeamId: 'h' }, 'h')?.label).toBe('Win · Forfeit')
    expect(teamOutcome({ ...base, status: 'forfeit', winnerTeamId: 'h' }, 'a')?.label).toBe('Loss · Forfeit')
    expect(teamOutcome({ ...base, status: 'forfeit', doubleForfeit: true, winnerTeamId: null }, 'a')).toEqual({ won: false, label: 'Loss · Double forfeit' })
  })
  it('is null without a team, for other teams and unsettled matches', () => {
    expect(teamOutcome({ ...base, status: 'confirmed', winnerTeamId: 'h' }, null)).toBeNull()
    expect(teamOutcome({ ...base, status: 'confirmed', winnerTeamId: 'h' }, 'x')).toBeNull()
    expect(teamOutcome({ ...base, status: 'scheduled', winnerTeamId: null }, 'h')).toBeNull()
  })
})
