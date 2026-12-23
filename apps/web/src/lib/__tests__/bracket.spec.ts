import { describe, expect, it } from 'vitest'
import { SLOTS, buildBracket, champion, defaultPlayoffNight, isBye, playoffCountdown, roundOneStart, slotName, type BracketMatchIn, type BracketTeam } from '../bracket'

const seeds: BracketTeam[] = Array.from({ length: 8 }, (_, i) => ({ id: `t${i + 1}`, tag: `T${i + 1}`, name: `Team ${i + 1}`, logoUrl: null }))
const t = (n: number) => seeds[n - 1]!
const match = (slot: string, home: number, away: number, winner: number | null, over: Partial<BracketMatchIn> = {}): BracketMatchIn => ({
  id: slot,
  slot,
  scheduledAt: '2026-12-20T01:30:00Z',
  timeTbd: false,
  status: winner ? 'confirmed' : 'scheduled',
  bestOf: slot === 'F' ? 7 : slot.startsWith('SF') ? 5 : 3,
  home: t(home),
  away: t(away),
  homeSeries: null,
  awaySeries: null,
  winnerTeamId: winner ? t(winner).id : null,
  forfeitTeamId: null,
  ...over,
})

describe('single-elimination layout', () => {
  it('has 7 matches, 1v8 4v5 2v7 3v6, best of 5 until a best-of-7 final', () => {
    expect(SLOTS).toHaveLength(7)
    expect(SLOTS.filter((s) => s.round === 1).map((s) => `${s.home}-${s.away}`)).toEqual([
      'seed:1-seed:8',
      'seed:4-seed:5',
      'seed:2-seed:7',
      'seed:3-seed:6',
    ])
    expect(SLOTS.filter((s) => s.bestOf === 5).map((s) => s.slot)).toEqual(['QF1', 'QF2', 'QF3', 'QF4', 'SF1', 'SF2'])
    expect(SLOTS.filter((s) => s.bestOf === 7).map((s) => s.slot)).toEqual(['F'])
    expect(slotName('SF2')).toBe('Semifinal 2')
    expect(slotName('F')).toBe('Final')
    expect(slotName(null)).toBeNull()
  })

  it('still names old double-elimination slots', () => {
    expect(slotName('GF')).toBe('Grand final')
  })

  it('labels empty slots by seed team or the match that feeds them', () => {
    const cols = buildBracket([], seeds)
    expect(cols.map((c) => c.title)).toEqual(['Quarterfinals', 'Semifinals', 'Final'])
    expect(cols.map((c) => c.slots.length)).toEqual([4, 2, 1])
    expect(cols[0]!.slots[0]!.homeLabel).toBe('Team 1')
    expect(cols[0]!.slots[0]!.awayLabel).toBe('Team 8')
    expect(cols[1]!.slots[0]!.homeLabel).toBe('Winner of QF 1')
    expect(cols[2]!.slots[0]!.awayLabel).toBe('Winner of SF 2')
  })

  it('places matches in their slots and skips canceled ones', () => {
    const cols = buildBracket([match('QF1', 1, 8, 1), match('SF1', 1, 4, null, { status: 'cancelled' })], seeds)
    expect(cols[0]!.slots[0]!.match?.id).toBe('QF1')
    expect(cols[1]!.slots[0]!.match).toBeNull()
  })

  it('shows a known winner in the next slot before its match exists', () => {
    const cols = buildBracket([match('QF1', 1, 8, 1), match('QF2', 4, 5, null)], seeds)
    const sf1 = cols[1]!.slots[0]!
    expect(sf1.match).toBeNull()
    expect(sf1.homeTeam?.id).toBe('t1')
    expect(sf1.awayTeam).toBeNull()
    expect(sf1.awayLabel).toBe('Winner of QF 2')
    expect(cols[2]!.slots[0]!.homeTeam).toBeNull()
  })

  it('gives the top seeds a bye with fewer than 8 teams', () => {
    const six = seeds.slice(0, 6)
    expect(SLOTS.filter((s) => isBye(s, six)).map((s) => s.slot)).toEqual(['QF1', 'QF3'])
    expect(SLOTS.some((s) => isBye(s, seeds) || isBye(s, []))).toBe(false)
    const cols = buildBracket([], six)
    expect(cols[0]!.slots[0]).toMatchObject({ homeLabel: 'Team 1', awayLabel: 'Bye', awayTeam: null })
    expect(cols[1]!.slots[0]).toMatchObject({ homeTeam: { id: 't1' }, awayTeam: null })
  })
})

describe('champion', () => {
  it('is the winner of the final, once it is settled', () => {
    expect(champion([match('F', 1, 3, null)])).toBeNull()
    expect(champion([match('F', 1, 3, 3)])?.id).toBe('t3')
    expect(champion([match('SF1', 1, 4, 1)])).toBeNull()
    expect(champion([match('F', 1, 3, 1, { status: 'forfeit' })])?.id).toBe('t1')
  })
})

describe('defaultPlayoffNight', () => {
  it('is the Saturday after the regular season, 8:30 PM, starting by 10 PM', () => {
    const add = (d: string, n: number) => new Date(Date.parse(`${d}T12:00:00Z`) + n * 864e5).toISOString().slice(0, 10)
    expect(defaultPlayoffNight('2026-12-14', add)).toEqual({ date: '2026-12-19', start: '20:30', startBy: '22:00' })
  })
})

describe('roundOneStart', () => {
  it('is the earliest quarterfinal, else the start of the night', () => {
    const qf = (slot: string, scheduledAt: string, status = 'scheduled') => ({ slot, scheduledAt, status })
    const start = '2026-12-20T01:30:00.000Z'
    expect(roundOneStart([], start)).toBe(start)
    expect(roundOneStart([], undefined)).toBe('')
    expect(roundOneStart([qf('QF1', start), qf('QF2', '2026-12-18T01:00:00Z'), qf('QF3', '2026-12-17T01:00:00Z', 'cancelled')], start)).toBe('2026-12-18T01:00:00.000Z')
  })
})

describe('playoffCountdown', () => {
  const start = '2026-12-20T01:30:00Z' // Sat, Dec 19, 8:30 PM ET
  const at = (now: string, decided = false) => playoffCountdown(start, decided, new Date(now))
  it('counts league calendar days, then says tonight', () => {
    expect(at('2026-12-13T15:00:00Z')).toBe('6 days')
    expect(at('2026-12-19T04:59:00Z')).toBe('1 day') // Friday 11:59 PM ET
    expect(at('2026-12-19T05:00:00Z')).toBe('Tonight')
  })
  it('is live from the start until the final is settled', () => {
    expect(at('2026-12-20T01:30:00Z')).toBe('Live now')
    expect(at('2026-12-20T05:00:00Z', true)).toBeNull()
    expect(playoffCountdown(null, false, new Date())).toBeNull()
  })
})
