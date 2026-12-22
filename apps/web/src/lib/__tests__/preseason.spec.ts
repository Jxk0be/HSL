import { describe, expect, it } from 'vitest'
import { crossesDivisions, preseasonMatchCount, preseasonPlan, preseasonTimeProblem, weekLabel } from '@/lib/preseason'

const now = new Date('2026-12-01T20:00:00Z')
const hours = (h: number) => new Date(now.getTime() + h * 3600_000)

describe('preseason helpers', () => {
  it('labels week 0 as Preseason', () => {
    expect(weekLabel(0)).toBe('Preseason')
    expect(weekLabel(0, true)).toBe('Pre')
    expect(weekLabel(4)).toBe('Week 4')
    expect(weekLabel(4, true)).toBe('Wk 4')
  })

  it('pairs teams in a circle: 2 matches each, 1 for two teams', () => {
    expect(preseasonMatchCount(1)).toBe(0)
    expect(preseasonMatchCount(2)).toBe(1)
    expect(preseasonMatchCount(3)).toBe(3)
    expect(preseasonMatchCount(7)).toBe(7)
  })

  describe('pairing by division', () => {
    const asc = { id: 'a', name: 'HSL Ascension', tier: 1 }
    const gen = { id: 'g', name: 'HSL Genesis', tier: 2 }
    const team = (name: string, divisionId: string | null) => ({ name, divisionId })
    const many = (n: number, divisionId: string | null) => Array.from({ length: n }, (_, i) => team(`${divisionId}${i}`, divisionId))

    it('uses one circle and ignores divisions with fewer than 2', () => {
      for (const divisions of [[], [asc]]) {
        const p = preseasonPlan([...many(2, 'a'), team('Free', null)], divisions)
        expect(p.groups).toHaveLength(1)
        expect(p).toMatchObject({ matches: 3, alone: [], unplaced: [], problem: null })
      }
      expect(preseasonPlan(many(1, 'a'), [asc])).toMatchObject({ alone: [], problem: 'At least 2 teams need to say yes.' })
    })

    it('makes a circle per division, top division first', () => {
      const p = preseasonPlan([...many(2, 'g'), ...many(5, 'a')], [gen, asc])
      expect(p.groups.map((g) => [g.division?.name, g.teams.length, g.matches])).toEqual([['HSL Ascension', 5, 5], ['HSL Genesis', 2, 1]])
      expect(p.matches).toBe(6)
    })

    it('names a lone team but still pairs the other division', () => {
      const p = preseasonPlan([...many(3, 'a'), team('Solo', 'g')], [asc, gen])
      expect(p.alone).toEqual([{ team: team('Solo', 'g'), division: gen }])
      expect(p).toMatchObject({ matches: 3, problem: null })
    })

    it('waits for a pair in some division and for unplaced teams', () => {
      expect(preseasonPlan([team('A', 'a'), team('B', 'g')], [asc, gen]).problem).toMatch(/same division/)
      const p = preseasonPlan([...many(3, 'a'), team('Lost', null)], [asc, gen])
      expect(p.problem).toBe('Not in a division yet: Lost.')
      expect(p.unplaced).toEqual([team('Lost', null)])
    })

    it('spots a pair split by a later division move', () => {
      const pair = { home: team('A', 'a'), away: team('B', 'g') }
      expect(crossesDivisions(pair, [asc, gen])).toBe(true)
      expect(crossesDivisions({ home: pair.home, away: team('C', 'a') }, [asc, gen])).toBe(false)
      expect(crossesDivisions(pair, [asc])).toBe(false)
    })
  })

  it('needs at least an hour of notice', () => {
    expect(preseasonTimeProblem(hours(0.5), { now })).toMatch(/1 hour/)
    expect(preseasonTimeProblem(hours(1), { now })).toBeNull()
  })

  it('must be before the regular season', () => {
    expect(preseasonTimeProblem(hours(48), { now, seasonStartsAt: hours(24) })).toMatch(/before the regular season/)
    expect(preseasonTimeProblem(hours(12), { now, seasonStartsAt: hours(24) })).toBeNull()
  })

  it('keeps 2 hours between matches', () => {
    const other = [{ scheduledAt: hours(10).toISOString(), label: 'NMG vs tV' }]
    expect(preseasonTimeProblem(hours(11), { now, otherMatches: other })).toMatch(/NMG vs tV/)
    expect(preseasonTimeProblem(hours(8.5), { now, otherMatches: other })).toMatch(/2 hours/)
    expect(preseasonTimeProblem(hours(12), { now, otherMatches: other })).toBeNull()
    expect(preseasonTimeProblem(hours(8), { now, otherMatches: other })).toBeNull()
  })
})
