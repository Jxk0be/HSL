import { describe, expect, it } from 'vitest'
import { afterDeadline, canPickTime, matchTimeProblem, proposalsStillCount, weekStart } from '../matchTime'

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
  it("keeps 1 hour between a team's matches", () => {
    const other = { ...m, id: 'm2', timeTbd: false, scheduledAt: '2027-01-08T01:00:00Z', home: { id: 'a' }, away: { id: 'c' } }
    expect(matchTimeProblem(new Date('2027-01-08T01:30:00Z'), m, [other], NOW)).toMatch(/1 hour/)
    expect(matchTimeProblem(new Date('2027-01-08T02:00:00Z'), m, [other], NOW)).toBeNull()
  })
  it("can't move an agreed time within an hour of it", () => {
    const set = { ...m, timeTbd: false, scheduledAt: new Date(NOW + 30 * 60_000).toISOString() }
    expect(matchTimeProblem(new Date('2027-01-08T02:00:00Z'), set, [], NOW)).toMatch(/within an hour/)
  })
})

describe('playoff rounds 1 and 2', () => {
  // Default Sat Jan 9, 8:30 PM ET; the teams can agree on a time up to 6 PM that day.
  const qf = { ...m, stage: 'playoff', timeTbd: false, scheduledAt: '2027-01-10T01:30:00Z', playBy: '2027-01-09T23:00:00Z' }
  it('can move earlier in the week and up to 6 PM on the playoff day, not past it', () => {
    expect(matchTimeProblem(new Date('2027-01-08T02:00:00Z'), qf, [], NOW)).toBeNull()
    expect(matchTimeProblem(new Date(qf.playBy), qf, [], NOW)).toBeNull()
    expect(matchTimeProblem(new Date('2027-01-09T23:15:00Z'), qf, [], NOW)).toMatch(/latest start teams can agree on.*6:00 PM ET/)
    expect(matchTimeProblem(new Date('2027-01-10T01:00:00Z'), qf, [], NOW)).toMatch(/latest start/)
  })
  it("doesn't cover the final, which has no limit because it can't be moved", () => {
    expect(matchTimeProblem(new Date('2027-01-08T02:00:00Z'), { ...qf, playBy: null }, [], NOW)).toMatch(/can't pick a time/)
  })
  it('offers the form until an hour before the limit', () => {
    const at = (iso: string) => Date.parse(iso)
    expect(canPickTime(qf, at('2027-01-09T22:00:00Z'))).toBe(true)
    expect(canPickTime(qf, at('2027-01-09T22:01:00Z'))).toBe(false)
    expect(canPickTime({ ...qf, scheduledAt: '2027-01-08T02:00:00Z' }, at('2027-01-08T01:30:00Z'))).toBe(false)
    expect(canPickTime({ ...qf, playBy: null }, NOW)).toBe(false)
    // Regular season: the deadline isn't a hard limit.
    expect(canPickTime(m, Date.parse(m.playBy!) + 3_600_000)).toBe(true)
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

describe('with an "agree by" deadline (Season 2)', () => {
  // Agree by Wed Jan 6, 5 PM ET; NOW is that day at noon.
  const s2 = { ...m, scheduleBy: '2027-01-06T22:00:00.000Z', timeSetByStaff: false }
  const fri = new Date('2027-01-09T01:00:00Z') // Fri 8 PM ET
  it('needs 5 hours of notice and a start by Sunday', () => {
    expect(matchTimeProblem(new Date(NOW + 5 * HOUR - 60_000), s2, [], NOW)).toMatch(/at least 5 hours/)
    expect(matchTimeProblem(new Date(NOW + 5 * HOUR), s2, [], NOW)).toBeNull()
    expect(matchTimeProblem(new Date(PLAY_BY), s2, [], NOW)).toBeNull()
    expect(matchTimeProblem(new Date(Date.parse(PLAY_BY) + 60_000), s2, [], NOW)).toMatch(/has to start by/)
  })
  it('keeps 2 hours from every league match, not only the teams’ own', () => {
    const other = { ...m, id: 'm2', timeTbd: false, scheduledAt: '2027-01-09T02:59:00Z', home: { id: 'x', tag: 'XXX' }, away: { id: 'y', tag: 'YYY' } }
    expect(matchTimeProblem(fri, s2, [other], NOW)).toMatch(/XXX vs YYY/)
    expect(matchTimeProblem(fri, s2, [{ ...other, scheduledAt: '2027-01-09T03:00:00Z' }], NOW)).toBeNull()
    expect(matchTimeProblem(fri, s2, [{ ...other, status: 'forfeit' }], NOW)).toBeNull()
    expect(matchTimeProblem(fri, s2, [{ ...other, timeTbd: true }], NOW)).toBeNull()
  })
  it('is up to Staff after the deadline, and once they set the time', () => {
    const at = Date.parse(s2.scheduleBy)
    expect(canPickTime(s2, at - 60_000)).toBe(true)
    expect(canPickTime(s2, at)).toBe(false)
    expect(matchTimeProblem(fri, s2, [], at)).toMatch(/Only Staff/)
    const locked = { ...s2, timeTbd: false, scheduledAt: fri.toISOString(), timeSetByStaff: true }
    expect(canPickTime(locked, NOW)).toBe(false)
    expect(matchTimeProblem(new Date('2027-01-08T01:00:00Z'), locked, [], NOW)).toMatch(/only Staff/)
  })
})
