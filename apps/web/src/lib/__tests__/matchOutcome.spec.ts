import { describe, expect, it } from 'vitest'
import { statusWord, teamOutcome } from '../matchOutcome'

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

describe('statusWord', () => {
  it('names every status but a plain scheduled match', () => {
    expect(statusWord({ status: 'scheduled' })).toBeNull()
    expect(statusWord({ status: 'confirmed' })).toBe('Final')
    expect(statusWord({ status: 'forfeit', doubleForfeit: true })).toBe('Double forfeit')
    expect(statusWord({ status: 'awaiting_reports' })).toBe('Waiting on reports')
  })
})
