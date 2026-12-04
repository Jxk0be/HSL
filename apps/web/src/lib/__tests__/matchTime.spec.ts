import { describe, expect, it } from 'vitest'
import { afterDeadline, matchTimeProblem, proposalsStillCount, weekStart } from '../matchTime'

const HOUR = 3_600_000
// Week of Mon Jan 4 2027; deadline Sun Jan 10, 7 PM EST.
const PLAY_BY = '2027-01-11T00:00:00.000Z'
const NOW = Date.parse('2027-01-06T17:00:00Z') // Wed noon ET
const m = {
  id: 'm1',
  status: 'scheduled',
  scheduledAt: PLAY_BY,
  timeTbd: true,
  playBy: PLAY_BY,
  home: { id: 'a' },
  away: { id: 'b' },
}

describe('matchTimeProblem', () => {
  it('accepts a time in the week, 1h+ away, by the deadline', () => {
    expect(matchTimeProblem(new Date('2027-01-08T02:00:00Z'), m, [], NOW)).toBeNull()
  })
  it('needs an hour of notice', () => {
    expect(matchTimeProblem(new Date(NOW + 30 * 60_000), m, [], NOW)).toMatch(/at least 1 hour/)
  })
  it('allows a time after the deadline (flagged), refuses one before the week', () => {
    const late = new Date(Date.parse(PLAY_BY) + 60_000)
    expect(matchTimeProblem(late, m, [], NOW)).toBeNull()
    expect(afterDeadline(late, m)).toBe(true)
    expect(afterDeadline(new Date('2027-01-08T02:00:00Z'), m)).toBe(false)
    expect(matchTimeProblem(new Date('2027-01-03T23:00:00Z'), m, [], Date.parse('2027-01-01T00:00:00Z'))).toMatch(/week/)
  })
  it("keeps 2 hours between a team's matches", () => {
    const other = { ...m, id: 'm2', timeTbd: false, scheduledAt: '2027-01-08T01:00:00Z', home: { id: 'a' }, away: { id: 'c' } }
    expect(matchTimeProblem(new Date('2027-01-08T02:00:00Z'), m, [other], NOW)).toMatch(/2 hours/)
    expect(matchTimeProblem(new Date('2027-01-08T03:00:00Z'), m, [other], NOW)).toBeNull()
  })
  it("can't move an agreed time within an hour of it", () => {
    const set = { ...m, timeTbd: false, scheduledAt: new Date(NOW + 30 * 60_000).toISOString() }
    expect(matchTimeProblem(new Date('2027-01-08T02:00:00Z'), set, [], NOW)).toMatch(/within an hour/)
  })
})

describe('helpers', () => {
  it('finds Monday 12 AM ET of the deadline week', () => {
    expect(weekStart(PLAY_BY).toISOString()).toBe('2027-01-04T05:00:00.000Z')
  })
  it('stops counting proposals 24 hours before the deadline', () => {
    expect(proposalsStillCount(PLAY_BY, Date.parse(PLAY_BY) - 25 * HOUR)).toBe(true)
    expect(proposalsStillCount(PLAY_BY, Date.parse(PLAY_BY) - 23 * HOUR)).toBe(false)
  })
})
