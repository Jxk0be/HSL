import { describe, expect, it } from 'vitest'
import { outcomeLine, statusLabel, type OutcomeInput } from '../matchOutcomeText'

const base: OutcomeInput = {
  status: 'confirmed',
  homeId: 'h',
  awayId: 'a',
  home: 'GB',
  away: 'JKRZ',
  homeSeries: 2,
  awaySeries: 1,
  forfeitTeamId: null,
  doubleForfeit: false,
  bestOf: 3,
  timeTbd: false,
}

describe('outcomeLine', () => {
  it('names the winner with their score first', () => {
    expect(outcomeLine(base)).toBe('GB won 2–1')
    expect(outcomeLine({ ...base, homeSeries: 0, awaySeries: 2 })).toBe('JKRZ won 2–0')
  })
  it('says who forfeited and who wins', () => {
    expect(outcomeLine({ ...base, status: 'forfeit', forfeitTeamId: 'h', homeSeries: 0, awaySeries: 2 })).toBe('GB forfeited, so JKRZ wins 2–0')
    expect(outcomeLine({ ...base, status: 'forfeit', forfeitTeamId: 'a', bestOf: 5 })).toBe('JKRZ forfeited, so GB wins 3–0')
    expect(outcomeLine({ ...base, status: 'forfeit', doubleForfeit: true })).toBe('Double forfeit: both teams take a 0–2 loss')
  })
  it('describes unplayed, canceled and disputed matches', () => {
    expect(outcomeLine({ ...base, status: 'scheduled', timeTbd: true })).toBe('Not played yet: no time agreed')
    expect(outcomeLine({ ...base, status: 'cancelled' })).toBe('Canceled: not played and not counted')
    expect(outcomeLine({ ...base, status: 'disputed', homeSeries: null, awaySeries: null })).toBe('Disputed: no agreed score yet')
    expect(outcomeLine({ ...base, status: 'awaiting_reports' })).toBe('Played: waiting for the captains to report')
  })
  it('labels statuses', () => {
    expect(statusLabel('confirmed')).toBe('Final')
    expect(statusLabel('cancelled')).toBe('Canceled')
  })
})
