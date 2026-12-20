import { describe, expect, it } from 'vitest'
import { slotDef, type BracketMatchIn, type BracketTeam } from '../bracket'
import { MAX_POINTS, bracketScore, cleanPicks, crowdOf, crowdShare, isMatchOpen, matchVerdict, picksLeft, sides, verdict, weekToShow, withPick, type Picks } from '../pickem'

const seeds: BracketTeam[] = Array.from({ length: 8 }, (_, i) => ({ id: `t${i + 1}`, tag: `T${i + 1}`, name: `Team ${i + 1}`, logoUrl: null }))
const favorites: Picks = { QF1: 't1', QF2: 't4', QF3: 't2', QF4: 't3', SF1: 't1', SF2: 't2', F: 't1' }
const result = (slot: string, home: number, away: number, winner: number, status = 'confirmed') =>
  ({ slot, status, home: seeds[home - 1], away: seeds[away - 1], winnerTeamId: `t${winner}` }) as BracketMatchIn

describe('bracket picks', () => {
  it('fills each match from the picks before it', () => {
    expect(sides(slotDef('QF2')!, seeds, {}).map((t) => t?.id)).toEqual(['t4', 't5'])
    expect(sides(slotDef('SF1')!, seeds, { QF1: 't8' }).map((t) => t?.id ?? null)).toEqual(['t8', null])
  })
  it('drops later picks of a team that no longer gets there, and keeps the rest', () => {
    expect(withPick(favorites, 'QF1', 't8', seeds)).toEqual({ QF1: 't8', QF2: 't4', QF3: 't2', QF4: 't3', SF2: 't2' })
    expect(withPick(favorites, 'QF2', 't5', seeds)).toEqual({ ...favorites, QF2: 't5' })
  })
  it('ignores picks from other seeds (an old draft)', () => {
    expect(cleanPicks({ QF1: 'gone', F: 't1' }, seeds)).toEqual({})
    expect(picksLeft({})).toBe(7)
    expect(picksLeft(favorites)).toBe(0)
  })
})

describe('scoring', () => {
  it('is 1, 2 and 4 points by round: 12 for a perfect bracket', () => expect(MAX_POINTS).toBe(12))
  it('counts a knocked-out team as wrong in later rounds too', () => {
    const played = [result('QF1', 1, 8, 8), result('QF3', 2, 7, 2, 'forfeit')]
    expect(verdict('QF1', 't1', played)).toBe('wrong')
    expect(verdict('F', 't1', played)).toBe('wrong')
    expect(verdict('SF2', 't2', played)).toBe('pending')
    // Lost QF1, SF1 and the final with t1: 12 − 1 − 2 − 4.
    expect(bracketScore(favorites, played, seeds)).toEqual({ points: 1, possible: 5 })
  })
  it('fills byes in by itself and scores nothing for them', () => {
    const six = seeds.slice(0, 6)
    expect(cleanPicks({}, six)).toEqual({ QF1: 't1', QF3: 't2' })
    expect(withPick({}, 'QF1', 't4', six).QF1).toBe('t1')
    expect(bracketScore(cleanPicks(favorites, six), [], six)).toEqual({ points: 0, possible: 10 })
  })
})

describe('weekly picks', () => {
  const now = Date.parse('2027-02-03T12:00:00Z')
  const m = (week: number, scheduledAt: string, over = {}) =>
    ({ stage: 'regular', counted: true, status: 'scheduled', winnerTeamId: null, week, scheduledAt, ...over })
  it('closes at the start', () => {
    expect(isMatchOpen(m(1, '2027-02-03T12:00:01Z'), now)).toBe(true)
    expect(isMatchOpen(m(1, '2027-02-03T12:00:00Z'), now)).toBe(false)
    expect(isMatchOpen(m(1, '2027-02-05T12:00:00Z', { status: 'confirmed' }), now)).toBe(false)
    expect(isMatchOpen(m(1, '2027-02-05T12:00:00Z', { stage: 'playoff' }), now)).toBe(false)
  })
  it('opens on the first week with picks left, else the last week', () => {
    const list = [m(1, '2027-01-30T12:00:00Z'), m(2, '2027-02-06T12:00:00Z'), m(3, '2027-02-13T12:00:00Z')]
    expect(weekToShow(list, now)).toBe(2)
    expect(weekToShow(list, now + 30 * 86_400_000)).toBe(3)
    expect(weekToShow([], now)).toBeNull()
  })
  it('judges a pick only once the match is settled', () => {
    expect(matchVerdict(m(1, '', { status: 'confirmed', winnerTeamId: 'a' }), 'a')).toBe('right')
    expect(matchVerdict(m(1, '', { status: 'confirmed', winnerTeamId: 'a' }), 'b')).toBe('wrong')
    expect(matchVerdict(m(1, '', { status: 'forfeit', winnerTeamId: null }), 'b')).toBe('pending')
    expect(matchVerdict(m(1, ''), undefined)).toBeNull()
  })
  it('counts brackets into a crowd', () => {
    const crowd = crowdOf([favorites, favorites, { ...favorites, F: 't2' }])
    expect(crowdShare(crowd, 'F', 't1')).toBe(67)
    expect(crowdShare(crowd, 'QF1', 't1')).toBe(100)
    expect(crowdOf([])).toEqual([])
  })
  it('shares out the crowd', () => {
    const crowd = [{ pick: 'F', team_id: 'a', picks: 2 }, { pick: 'F', team_id: 'b', picks: 1 }]
    expect(crowdShare(crowd, 'F', 'a')).toBe(67)
    expect(crowdShare(crowd, 'F', 'c')).toBe(0)
    expect(crowdShare(crowd, 'SF1', 'a')).toBeNull()
  })
})
