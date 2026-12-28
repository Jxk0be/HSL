import { describe, expect, it } from 'vitest'
import { isMine, postingBlocked, postProblem, scrimDivisions, splitScrims, type Scrim, type ScrimTeam } from '../scrims'

const NOW = Date.parse('2027-01-04T18:00:00Z')
const inMin = (m: number) => new Date(NOW + m * 60_000)
const team = (id: string, division: string | null = null): ScrimTeam => ({ id, name: id, tag: id, logo_url: null, division_id: division, division })
const scrim = (o: Partial<Scrim> = {}): Scrim => ({ id: 's', status: 'open', starts_at: inMin(300).toISOString(), best_of: 5, note: null, team: team('a'), opponent: null, problem: null, channel_id: null, ...o })

describe('splitScrims', () => {
  const board = {
    team_id: 'a',
    can_manage: true,
    scrims: [
      scrim({ id: 'own' }),
      scrim({ id: 'taken', status: 'set', team: team('b'), opponent: team('a') }),
      scrim({ id: 'open', team: team('b', 'Genesis') }),
      scrim({ id: 'started', team: team('b'), starts_at: inMin(-1).toISOString() }),
      scrim({ id: 'playing', status: 'set', team: team('b', 'Genesis'), opponent: team('c', 'Ascension'), starts_at: inMin(-30).toISOString() }),
    ],
  }
  const ids = (l: Scrim[]) => l.map((s) => s.id)

  it("puts my team's first and drops open posts that started", () => {
    const r = splitScrims(board, '', NOW)
    expect([ids(r.mine), ids(r.open), ids(r.set)]).toEqual([['own', 'taken'], ['open'], ['playing']])
  })

  it('filters others by either team’s division, never my own', () => {
    const r = splitScrims(board, 'Ascension', NOW)
    expect([ids(r.mine), ids(r.open), ids(r.set)]).toEqual([['own', 'taken'], [], ['playing']])
  })

  it('nothing is mine without a team', () => {
    expect(isMine(scrim(), null)).toBe(false)
  })

  it('offers divisions only with 2 or more', () => {
    expect(scrimDivisions(board).map((d) => d.label)).toEqual(['Ascension', 'Genesis'])
    expect(scrimDivisions({ ...board, scrims: board.scrims.slice(0, 3) })).toEqual([])
  })
})

describe('postProblem', () => {
  it('needs a time 15 minutes to 14 days ahead', () => {
    expect(postProblem(null, [], NOW)).toMatch(/Pick a day/)
    expect(postProblem(inMin(14), [], NOW)).toMatch(/15 minutes/)
    expect(postProblem(inMin(15), [], NOW)).toBeNull()
    expect(postProblem(inMin(14 * 24 * 60 + 1), [], NOW)).toMatch(/14 days/)
  })

  it('keeps 2 hours from a set scrim and 1 hour from an open post', () => {
    const set = scrim({ status: 'set' })
    expect(postProblem(inMin(181), [set], NOW)).toMatch(/within 2 hours/)
    expect(postProblem(inMin(180), [set], NOW)).toBeNull()
    expect(postProblem(inMin(241), [scrim()], NOW)).toMatch(/already has a post/)
    expect(postProblem(inMin(240), [scrim()], NOW)).toBeNull()
  })

  it('stops at 3 open posts; set scrims don’t count', () => {
    expect(postingBlocked([scrim(), scrim(), scrim({ status: 'set' })])).toBeNull()
    expect(postingBlocked([scrim(), scrim(), scrim()])).toMatch(/3 open posts/)
  })
})
