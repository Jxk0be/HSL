import { describe, expect, it } from 'vitest'
import { divisionChoices, divisionForRank, groupByDivision, rangeLabel, rangeProblem, rankInRange, teamPlacement, type RankedDivision } from '@/lib/divisionRanks'

const asc: RankedDivision = { id: 'a', name: 'Ascension', tier: 1, minRank: 'crimson_2', maxRank: 'iridescent' }
const gen: RankedDivision = { id: 'g', name: 'Genesis', tier: 2, minRank: 'gold', maxRank: 'crimson_1' }
const open: RankedDivision = { id: 'o', name: 'Open', tier: 3, minRank: null, maxRank: null }

describe('divisionForRank', () => {
  it('places ranks by range', () => {
    expect(divisionForRank([asc, gen], 'gold')?.id).toBe('g')
    expect(divisionForRank([asc, gen], 'crimson_1')?.id).toBe('g')
    expect(divisionForRank([asc, gen], 'crimson_2')?.id).toBe('a')
    expect(divisionForRank([asc, gen], 'iridescent')?.id).toBe('a')
  })

  it('has no division for ranks outside every range, the old Crimson or no rank', () => {
    expect(divisionForRank([asc, gen], 'silver')).toBeNull()
    expect(divisionForRank([asc, gen], 'top250')).toBeNull()
    expect(divisionForRank([asc, gen], 'crimson')).toBeNull()
    expect(divisionForRank([asc, gen], null)).toBeNull()
  })

  it('prefers a ranged division over an open one', () => {
    expect(divisionForRank([open, asc, gen], 'gold')?.id).toBe('g')
    expect(divisionForRank([open, asc, gen], 'silver')?.id).toBe('o')
    expect(rankInRange('crimson', open)).toBe(true)
  })
})

describe('rangeLabel', () => {
  it('reads naturally', () => {
    expect(rangeLabel(gen)).toBe('Gold – Crimson 1')
    expect(rangeLabel({ minRank: 'crimson_2', maxRank: null })).toBe('Crimson 2 and up')
    expect(rangeLabel({ minRank: null, maxRank: 'diamond' })).toBe('Up to Diamond')
    expect(rangeLabel({ minRank: 'gold', maxRank: 'gold' })).toBe('Gold')
    expect(rangeLabel(open)).toBe('Any rank')
  })
})

describe('rangeProblem', () => {
  it('refuses overlaps, a reversed range and the old Crimson', () => {
    expect(rangeProblem({ minRank: 'crimson_1', maxRank: 'crimson_3' }, [asc, gen])).toMatch(/overlaps Ascension/)
    expect(rangeProblem({ minRank: 'iridescent', maxRank: 'gold' }, [])).toMatch(/at or below/)
    expect(rangeProblem({ minRank: 'crimson', maxRank: null }, [])).toMatch(/Crimson 1, 2 or 3/)
  })

  it('allows ranges that fit and ignores open divisions', () => {
    expect(rangeProblem({ minRank: 'gold', maxRank: 'crimson_1' }, [asc, open])).toBeNull()
    expect(rangeProblem({ minRank: null, maxRank: null }, [asc, gen])).toBeNull()
  })
})

describe('divisionChoices', () => {
  it('marks the home division and blocks the ones below the captain', () => {
    const c = divisionChoices([asc, gen], 'crimson_3')
    expect(c.map((x) => [x.division.id, x.fits, x.blocked])).toEqual([
      ['a', true, false],
      ['g', false, true],
    ])
    const low = divisionChoices([asc, gen], 'gold')
    expect(low.map((x) => [x.division.id, x.fits, x.blocked])).toEqual([
      ['a', false, false],
      ['g', true, false],
    ])
  })
})

describe('teamPlacement', () => {
  it('follows a Staff placement over the rank', () => {
    // Placed in Genesis: a Crimson 3 player fits a Genesis team.
    const fits = teamPlacement([asc, gen], 'g', [{ name: 'Zed', rank: 'crimson_3', placedDivisionId: 'g' }])
    expect(fits.warnings).toEqual([])
    expect(fits.suggested?.id).toBe('g')
    // Placed in Ascension: a Gold player makes the team an Ascension one.
    const up = teamPlacement([asc, gen], 'g', [{ name: 'Ace', rank: 'gold', placedDivisionId: 'a' }])
    expect(up.suggested?.id).toBe('a')
    expect(up.warnings).toEqual(['This team should be in Ascension: Staff placed Ace there.'])
  })


  it('suggests the division of the highest rank and warns about players above the current one', () => {
    const p = teamPlacement([asc, gen], 'g', [
      { name: 'Ace', rank: 'gold' },
      { name: 'Zed', rank: 'crimson_3' },
    ])
    expect(p.suggested?.id).toBe('a')
    expect(p.warnings).toEqual(['This team should be in Ascension: Zed is Crimson 3.'])
  })

  it('is quiet for a roster that fits, and flags missing or unusable ranks', () => {
    expect(teamPlacement([asc, gen], 'g', [{ name: 'Ace', rank: 'gold' }]).warnings).toEqual([])
    expect(
      teamPlacement([asc, gen], 'g', [
        { name: 'Old', rank: 'crimson' },
        { name: 'None', rank: null },
      ]).warnings,
    ).toEqual(["Old hasn't chosen a Crimson tier yet.", 'None has no rank on their profile.'])
    expect(teamPlacement([asc, gen], null, []).warnings).toEqual(['No division picked yet.'])
  })
})

describe('teamPlacement: playing up and managers', () => {
  it('warns when nobody on the roster reaches the division', () => {
    const gold = { name: 'Ace', rank: 'gold' } as const
    expect(teamPlacement([asc, gen], 'a', [gold, { name: 'Dee', rank: 'diamond' }]).warnings).toEqual([
      'Playing up: the highest rank here is Diamond, and Ascension starts at Crimson 2.',
    ])
    expect(teamPlacement([asc, gen], 'a', [gold, { name: 'Zed', rank: 'crimson_2' }]).warnings).toEqual([])
    expect(teamPlacement([asc, gen], 'a', [{ ...gold, placedDivisionId: 'a' }, { name: 'Dee', rank: 'diamond' }]).warnings).toEqual([])
  })
  it("doesn't count the manager's rank", () => {
    const p = teamPlacement([asc, gen], 'g', [
      { name: 'Ace', rank: 'gold' },
      { name: 'Boss', rank: 'iridescent', isManager: true },
    ])
    expect(p.suggested?.id).toBe('g')
    expect(p.warnings).toEqual([])
  })
})

describe('groupByDivision', () => {
  const items = [
    { n: 1, d: 'g' },
    { n: 2, d: 'a' },
    { n: 3, d: null },
    { n: 4, d: 'g' },
  ]
  it('keeps one plain group with fewer than 2 divisions', () => {
    expect(groupByDivision(items, [gen], (i) => i.d)).toEqual([{ division: null, items }])
  })
  it('groups by tier with unplaced last and empty divisions left out', () => {
    const g = groupByDivision(items, [gen, asc, open], (i) => i.d)
    expect(g.map((x) => [x.division?.id ?? null, x.items.map((i) => i.n)])).toEqual([
      ['a', [2]],
      ['g', [1, 4]],
      [null, [3]],
    ])
  })
})
