import { describe, expect, it } from 'vitest'
import { SLOTS, buildDoubleBracket, champion, defaultStageDates, slotName, type BracketMatchIn, type BracketTeam } from '../bracket'

const seeds: BracketTeam[] = Array.from({ length: 8 }, (_, i) => ({ id: `t${i + 1}`, tag: `T${i + 1}`, name: `Team ${i + 1}`, logoUrl: null }))
const t = (n: number) => seeds[n - 1]!
const match = (slot: string, home: number, away: number, winner: number | null, over: Partial<BracketMatchIn> = {}): BracketMatchIn => ({
  id: slot,
  slot,
  scheduledAt: '2027-01-07T00:00:00Z',
  timeTbd: false,
  status: winner ? 'confirmed' : 'scheduled',
  bestOf: slot.startsWith('GF') ? 5 : 3,
  home: t(home),
  away: t(away),
  homeSeries: null,
  awaySeries: null,
  winnerTeamId: winner ? t(winner).id : null,
  forfeitTeamId: null,
  ...over,
})

describe('double-elimination layout', () => {
  it('has 15 slots with the grand final and reset as best-of-5', () => {
    expect(SLOTS).toHaveLength(15)
    expect(SLOTS.filter((s) => s.bestOf === 5).map((s) => s.slot)).toEqual(['GF', 'GF2'])
    expect(slotName('LR2B')).toBe('Losers round 2, match 2')
    expect(slotName(null)).toBeNull()
  })

  it('labels empty slots by seed or feeder', () => {
    const v = buildDoubleBracket([], seeds)
    expect(v.winners[0]!.slots.map((s) => `${s.homeLabel} v ${s.awayLabel}`)).toEqual([
      'Team 1 v Team 8',
      'Team 4 v Team 5',
      'Team 2 v Team 7',
      'Team 3 v Team 6',
    ])
    expect(v.losers[1]!.slots[0]!.homeLabel).toBe('Loser of WSF 2')
    expect(v.losers[1]!.slots[0]!.awayLabel).toBe('Winner of LR1 1')
    expect(v.final).toHaveLength(1)
  })

  it('shows the reset only once it exists, ignoring canceled matches', () => {
    const gf = match('GF', 1, 2, 2)
    expect(buildDoubleBracket([gf, match('GF2', 1, 2, null, { status: 'cancelled' })], seeds).final).toHaveLength(1)
    expect(buildDoubleBracket([gf, match('GF2', 1, 2, null)], seeds).final).toHaveLength(2)
  })
})

describe('champion', () => {
  it('is the winners-bracket team when it takes the grand final', () => {
    expect(champion([match('GF', 1, 2, 1)])?.id).toBe('t1')
  })
  it('waits for the reset when the losers-bracket team wins the grand final', () => {
    expect(champion([match('GF', 1, 2, 2)])).toBeNull()
    expect(champion([match('GF', 1, 2, 2), match('GF2', 1, 2, 2)])?.id).toBe('t2')
  })
  it('is nobody before the grand final', () => {
    expect(champion([match('WF', 1, 2, 1)])).toBeNull()
  })
})

describe('default deadlines', () => {
  it('runs Thursday/Sunday for three weeks from the first playoff Monday', () => {
    const add = (d: string, n: number) => new Date(Date.parse(`${d}T12:00:00Z`) + n * 86_400_000).toISOString().slice(0, 10)
    const d = defaultStageDates('2027-01-04', add)
    expect([d.WQF, d.WSF, d.LR1, d.LR2, d.WF, d.LR3, d.LF, d.GF, d.GF2]).toEqual([
      '2027-01-07',
      '2027-01-10',
      '2027-01-10',
      '2027-01-14',
      '2027-01-17',
      '2027-01-17',
      '2027-01-21',
      '2027-01-24',
      '2027-01-24',
    ])
  })
})
