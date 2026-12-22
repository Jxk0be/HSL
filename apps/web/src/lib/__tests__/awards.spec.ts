import { describe, expect, it } from 'vitest'
import { awardGroups, awardStandings, factLine, samePicks, togglePick, validPicks, winnersByAward, type AwardCategory, type AwardNominee, type AwardWinner } from '../awards'

const nominee = (id: string, category: AwardCategory, division_id: string | null = null, removed_reason: string | null = null): AwardNominee => ({
  id, category, division_id, user_id: id, name: id, avatar_url: null, team: null, facts: {}, votes: null, result: null, removed_reason,
})

describe('awardGroups', () => {
  it('lists awards in ballot order and leaves out empty ones and removed nominees', () => {
    const groups = awardGroups({ divisions: [], nominees: [nominee('c', 'caster'), nominee('m', 'mvp'), nominee('s', 'best_sub', null, 'left')] })
    expect(groups.map((g) => g.label)).toEqual(['MVP', 'Caster of the Season'])
  })
  it('splits player awards by division and keeps league-wide ones for everyone', () => {
    const page = {
      divisions: [{ id: 'd1', name: 'Ascension' }, { id: 'd2', name: 'Genesis' }],
      nominees: [nominee('a', 'mvp', 'd1'), nominee('b', 'mvp', 'd2'), nominee('c', 'caster')],
    }
    expect(awardGroups(page).map((g) => g.divisionName)).toEqual(['Ascension', 'Genesis', null])
    expect(awardGroups(page, 'd2').map((g) => g.key)).toEqual(['mvp:d2', 'caster:'])
  })
})

describe('togglePick', () => {
  const [mvp, team] = awardGroups({ divisions: [], nominees: [...['a', 'b'].map((x) => nominee(x, 'mvp')), ...['1', '2', '3', '4', '5'].map((x) => nominee(x, 'all_hsl'))] })
  it('swaps a single pick and leaves other awards alone', () => {
    expect(togglePick(['a', '1'], mvp!, 'b')).toEqual(['1', 'b'])
    expect(togglePick(['a', '1'], mvp!, 'a')).toEqual(['1'])
  })
  it('stops at four for the All-HSL team', () => {
    expect(togglePick(['1', '2', '3'], team!, '4')).toEqual(['1', '2', '3', '4'])
    expect(togglePick(['a', '1', '2', '3', '4'], team!, '5')).toEqual(['a', '1', '2', '3', '4'])
    expect(togglePick(['1', '2', '3', '4'], team!, '2')).toEqual(['1', '3', '4'])
  })
})

describe('awardStandings', () => {
  const rows = (cat: AwardCategory, ids: string[], votes: Record<string, number>, voted: number) =>
    awardStandings(awardGroups({ divisions: [], nominees: ids.map((x) => nominee(x, cat)) })[0]!, { votes, voted: { [`${cat}:`]: voted } })
      .map((r) => [r.nominee.id, r.votes, r.percent, r.leading])
  it('sorts by votes with each share, and a tie leads together', () => {
    expect(rows('mvp', ['a', 'b', 'c'], { b: 2, c: 1 }, 3)).toEqual([['b', 2, 67, true], ['c', 1, 33, false], ['a', 0, 0, false]])
    expect(rows('mvp', ['a', 'b'], { a: 1, b: 1 }, 2).map((r) => r[3])).toEqual([true, true])
  })
  it('counts All-HSL shares per voter and leads with four', () => {
    expect(rows('all_hsl', ['1', '2', '3', '4', '5'], { 1: 4, 2: 4, 3: 3, 4: 2, 5: 1 }, 4)).toEqual([
      ['1', 4, 100, true], ['2', 4, 100, true], ['3', 3, 75, true], ['4', 2, 50, true], ['5', 1, 25, false],
    ])
  })
  it('nobody leads without votes', () => {
    expect(rows('mvp', ['a', 'b'], {}, 0)).toEqual([['a', 0, 0, false], ['b', 0, 0, false]])
  })
})

it('validPicks drops removed, blocked and unknown nominees', () => {
  const list = [nominee('a', 'mvp'), nominee('b', 'mvp', null, 'left'), nominee('c', 'mvp')]
  expect(validPicks(['a', 'b', 'c', 'x'], list, { c: 'teammate' })).toEqual(['a'])
})

it('samePicks ignores the order', () => {
  expect(samePicks(['a', 'b'], ['b', 'a'])).toBe(true)
  expect(samePicks(['a'], ['a', 'b'])).toBe(false)
})

it('factLine says what matters for each award', () => {
  expect(factLine({ category: 'mvp', facts: { kd: 1.4, maps: 12 } })).toBe('1.40 K/D · 12 maps')
  expect(factLine({ category: 'most_improved', facts: { early: 0.8, late: 1.1 } })).toBe('0.80 → 1.10 K/D')
  expect(factLine({ category: 'best_captain', facts: { wins: 7, losses: 2 } })).toBe('7–2 in series')
  expect(factLine({ category: 'caster', facts: { casts: 1 } })).toBe('1 match cast')
})

it('winnersByAward groups the All-HSL team and names the division', () => {
  const w = (category: string, name: string, division_name: string | null = null) => ({ category, name, division_name }) as AwardWinner
  const rows = winnersByAward([w('caster', 'x'), w('all_hsl', 'a', 'Genesis'), w('all_hsl', 'b', 'Genesis'), w('mvp', 'm', 'Genesis')])
  expect(rows.map((r) => [r.label, r.winners.length])).toEqual([['Genesis MVP', 1], ['Genesis All-HSL Team', 2], ['Caster of the Season', 1]])
})
