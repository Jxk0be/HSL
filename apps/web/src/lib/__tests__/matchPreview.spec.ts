import { describe, expect, it } from 'vitest'
import { buildMatchPreview, previewFacts, streak, type PreviewStanding } from '../matchPreview'
import type { ScoutMatch } from '../scoutReport'

const st = (rank: number, wins: number, losses: number, last5: string[] = []): PreviewStanding => ({ rank, wins, losses, winPct: 50, mapDiff: 0, last5 })
const team = (id: string) => ({ id, tag: id.toUpperCase(), name: id })

function match(id: string, home: string, away: string, winner: string, maps: [string, string][] = []): ScoutMatch {
  return {
    id,
    status: 'confirmed',
    scheduledAt: `2026-12-0${id.length}T00:00:00Z`,
    home: team(home),
    away: team(away),
    homeSeries: winner === home ? 2 : 1,
    awaySeries: winner === away ? 2 : 1,
    winnerTeamId: winner,
    forfeitTeamId: null,
    doubleForfeit: false,
    bestOf: 3,
    maps: maps.map(([mode, w], i) => ({ number: i + 1, modeId: mode, mode, modeSlot: 1, mapId: `m${i}`, map: `Map ${i}`, mapImageUrl: null, homeScore: 1, awayScore: 0, winnerTeamId: w })),
  }
}

describe('streak', () => {
  it('counts the newest run', () => {
    expect(streak(['W', 'W', 'L', 'W'])).toEqual({ kind: 'W', count: 2 })
    expect(streak(['L'])).toEqual({ kind: 'L', count: 1 })
    expect(streak([])).toBeNull()
  })
})

describe('previewFacts', () => {
  const modes = [{ id: 'hp', name: 'Hardpoint', home: { wins: 3, losses: 0 }, away: { wins: 1, losses: 2 } }]
  it('notes a first meeting, streaks, a standings gap and an unbeaten mode', () => {
    const facts = previewFacts({ home: { tag: 'A', standing: st(1, 5, 0, ['W', 'W', 'W', 'W', 'W']) }, away: { tag: 'B', standing: st(6, 1, 4, ['L', 'L']) } }, modes, null)
    expect(facts).toEqual([
      'First meeting between these two teams.',
      'A have won 5 in a row.',
      'A sit 5 places above B in the standings.',
      'A are unbeaten in Hardpoint (3 maps); B are 1–2.',
    ])
  })
  it('says nothing before anyone has played', () => {
    expect(previewFacts({ home: { tag: 'A', standing: st(1, 0, 0) }, away: { tag: 'B', standing: st(2, 0, 0) } }, [], null)).toEqual([])
  })
  it('calls neighbors neighbors', () => {
    expect(previewFacts({ home: { tag: 'A', standing: st(3, 2, 1) }, away: { tag: 'B', standing: st(2, 2, 1) } }, [], null)).toContain(
      'Neighbors in the standings: A 3rd, B 2nd.',
    )
  })
})

describe('buildMatchPreview', () => {
  it('reads the last meeting from the home side and keeps the top 3 rostered players', () => {
    const stat = (key: string, kd: number) => ({ player_key: key, user_id: key, name: key, avatar_url: null, maps_played: 6, kd, kills: 10 })
    const p = buildMatchPreview({
      home: team('a'),
      away: team('b'),
      matches: [match('x', 'b', 'a', 'b', [['hp', 'b'], ['hp', 'a']]), match('yy', 'a', 'c', 'a')],
      standings: { a: st(1, 1, 1), b: st(2, 1, 0) },
      stats: { home: [stat('p1', 1.2), stat('p2', 0.9), stat('p3', 1.5), stat('p4', 1.0), stat('gone', 3)], away: [] },
      roster: new Set(['p1', 'p2', 'p3', 'p4']),
    })
    expect(p.lastMeeting?.won).toBe(false)
    expect(p.home.players.map((x) => x.key)).toEqual(['p3', 'p1', 'p4'])
    expect(p.modes).toEqual([{ id: 'hp', name: 'hp', home: { wins: 1, losses: 1 }, away: { wins: 1, losses: 1 } }])
    expect(p.facts[0]).toBe('Rematch: B won their last meeting 2–1.')
  })
})
