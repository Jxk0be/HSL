import { describe, expect, it } from 'vitest'
import { hasNoShows, nextNoShowChange, noShowPhase, toNoShow } from '../noShow'

const AT = '2027-01-09T01:00:00.000Z'
const start = Date.parse(AT)
const MIN = 60_000
const m = { id: 'm', stage: 'regular', status: 'scheduled', scheduledAt: AT, timeTbd: false, scheduleBy: '2027-01-06T22:00:00.000Z' }

describe('no-show reports', () => {
  it('opens 15 minutes after the start and ends after an hour', () => {
    const at = (min: number) => noShowPhase(m, start + min * MIN)
    expect([-1, 0, 14, 15, 59, 60].map(at)).toEqual([null, 'soon', 'soon', 'open', 'open', null])
  })
  it('only in an unsettled regular-season match with the new rules and a time', () => {
    const now = start + 20 * MIN
    for (const change of [{ scheduleBy: null }, { stage: 'playoff' }, { timeTbd: true }, { status: 'forfeit' }, { status: 'confirmed' }, { status: 'disputed' }]) {
      expect(noShowPhase({ ...m, ...change }, now)).toBeNull()
    }
    expect(hasNoShows({ ...m, status: 'forfeit' })).toBe(true)
  })
  it('knows when an open page has to look again', () => {
    expect(nextNoShowChange(m, start - 1)).toBe(start)
    expect(nextNoShowChange(m, start)).toBe(start + 15 * MIN)
    expect(nextNoShowChange(m, start + 15 * MIN)).toBe(start + 60 * MIN)
    expect(nextNoShowChange(m, start + 60 * MIN)).toBeNull()
    expect(nextNoShowChange({ ...m, scheduleBy: null }, start)).toBeNull()
  })
  it('reads the report', () => {
    const report = { team_id: 'a', absent_team_id: 'b', at: AT, overturned_at: AT, overturn_reason: 'They came', stands: false }
    expect(toNoShow({ may_report: false, problem: null, report }).report?.overturned).toEqual({ at: AT, reason: 'They came' })
    expect(toNoShow({ may_report: true, problem: null, report: null }).report).toBeNull()
  })
})
