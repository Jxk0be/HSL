import { describe, expect, it } from 'vitest'
import { groupMatches } from '../matchGroups'

const match = (id: string, week: number, at: string, extra: object = {}) => ({
  id, week, stage: 'regular' as 'regular' | 'playoff' | 'preseason', status: 'scheduled', timeTbd: false, scheduledAt: at, bracketSlot: null as string | null, ...extra,
})
const po = (slot: string, at = '2026-12-20T01:30:00Z') => match(slot, 5, at, { stage: 'playoff', bracketSlot: slot })
const list = [
  po('SF1', '2026-12-20T03:00:00Z'), po('QF2'), po('QF3'), po('QF1'), po('QF4'),
  match('b2', 2, '2026-11-24T01:00:00Z'), match('tbd', 1, '2026-11-16T00:00:00Z', { timeTbd: true }),
  match('off', 1, '2026-11-15T00:00:00Z', { status: 'cancelled' }), match('a1', 1, '2026-11-18T01:00:00Z'),
  match('pre', 0, '2026-11-10T01:00:00Z', { stage: 'preseason' }),
]
const shape = (view: Parameters<typeof groupMatches>[1]) => groupMatches(list, view).map((g) => [g.title, g.matches.map((m) => m.id)])

describe('groupMatches', () => {
  it('groups everything by week and playoff round, in playing order', () => {
    expect(shape('all')).toEqual([
      ['Preseason', ['pre']],
      ['Week 1', ['a1', 'tbd', 'off']],
      ['Week 2', ['b2']],
      ['Quarterfinals', ['QF1', 'QF2', 'QF3', 'QF4']],
      ['Semifinals', ['SF1']],
    ])
  })
  it('lists one week without a title, and the playoffs by round', () => {
    expect(shape('w1')).toEqual([[null, ['a1', 'tbd', 'off']]])
    expect(shape('pre')).toEqual([[null, ['pre']]])
    expect(groupMatches(list, 'po').map((g) => g.round)).toEqual([1, 2])
    expect(shape('w9')).toEqual([])
  })
  it('leaves the list it was given alone', () => {
    const before = list.map((m) => m.id)
    groupMatches(list, 'all')
    expect(list.map((m) => m.id)).toEqual(before)
  })
})
