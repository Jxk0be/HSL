import { describe, expect, it } from 'vitest'
import type { MatchCardData } from '@/composables/useMatches'
import { featuredMatches, playoffSeeds, seasonChampion, seasonTotals } from '../seasonHub'

const team = (id: string) => ({ id, name: id, tag: id, logoUrl: null })
const match = (id: string, over: Partial<MatchCardData> = {}): MatchCardData => ({
  id,
  seasonId: 's',
  divisionId: null,
  week: 1,
  stage: 'regular',
  playoffRound: null,
  status: 'scheduled',
  scheduledAt: '2026-12-01T00:00:00Z',
  defaultAt: '2026-12-01T00:00:00Z',
  timeTbd: false,
  playBy: null,
  home: team(`${id}h`),
  away: team(`${id}a`),
  homeSeries: null,
  awaySeries: null,
  winnerTeamId: null,
  forfeitTeamId: null,
  doubleForfeit: false,
  counted: true,
  broadcastLive: false,
  broadcastUrl: null,
  broadcastBy: null,
  vodUrl: null,
  confirmedAt: null,
  bestOf: 3,
  bracketSlot: null,
  ...over,
})
const won = (home: number, away: number, id: string): Partial<MatchCardData> => ({
  status: 'confirmed',
  homeSeries: home,
  awaySeries: away,
  winnerTeamId: home > away ? `${id}h` : `${id}a`,
})
const slot = (s: string, over: Partial<MatchCardData> = {}) => match(s, { stage: 'playoff', bracketSlot: s, ...over })
const ids = (matches: MatchCardData[]) => featuredMatches(matches)?.matches.map((m) => m.id)

describe('featuredMatches', () => {
  it('is null without a schedule', () => expect(featuredMatches([])).toBeNull())
  it('shows what is next: live, then by time, then no time yet', () => {
    const list = [
      match('tbd', { timeTbd: true, scheduledAt: '2026-11-01T00:00:00Z' }),
      match('late', { scheduledAt: '2026-12-03T00:00:00Z' }),
      match('soon'),
      match('live', { broadcastLive: true, scheduledAt: '2026-12-09T00:00:00Z' }),
      match('off', { status: 'cancelled' }),
    ]
    expect(ids(list)).toEqual(['live', 'soon', 'late', 'tbd'])
  })
  it('falls back to the latest results', () => {
    expect(featuredMatches([match('a', won(2, 0, 'a')), match('b', { ...won(2, 1, 'b'), scheduledAt: '2026-12-05T00:00:00Z' })])).toMatchObject({
      title: 'Latest results',
      matches: [{ id: 'b' }, { id: 'a' }],
    })
  })
  it('follows the playoff round being played, in bracket order', () => {
    const qfs = ['QF2', 'QF1', 'QF4', 'QF3']
    expect(ids([match('r'), ...qfs.map((s) => slot(s))])).toEqual(['QF1', 'QF2', 'QF3', 'QF4'])
    const done = qfs.map((s) => slot(s, won(2, 0, s)))
    expect(featuredMatches([...done, slot('SF1'), slot('SF2', { status: 'cancelled' })])).toMatchObject({ title: 'Semifinals', matches: [{ id: 'SF1' }] })
    const end = [...done, slot('SF1', won(3, 2, 'SF1')), slot('SF2', won(3, 0, 'SF2')), slot('F', won(1, 4, 'F'))]
    expect(ids(end)).toEqual(['F', 'SF1', 'SF2'])
    expect(seasonChampion(end)?.id).toBe('Fa')
    expect(seasonChampion(done)).toBeNull()
  })
})

describe('playoffSeeds', () => {
  it('reads them from the quarterfinals', () => {
    expect([...playoffSeeds([slot('QF2'), slot('SF1'), match('r')])]).toEqual([['QF2h', 4], ['QF2a', 5]])
  })
})

describe('seasonTotals', () => {
  it('counts played maps and series that went the distance', () => {
    const list = [
      match('a', won(2, 1, 'a')),
      match('b', won(0, 2, 'b')),
      match('c', { ...won(2, 3, 'c'), bestOf: 5 }),
      match('ff', { status: 'forfeit', winnerTeamId: 'ffh', forfeitTeamId: 'ffa' }),
      match('pre', { ...won(2, 1, 'pre'), stage: 'preseason' }),
      match('no', { ...won(2, 1, 'no'), counted: false }),
      match('open'),
    ]
    expect(seasonTotals(list)).toEqual({ settled: 4, maps: 10, distance: 2, played: 3 })
  })
})
