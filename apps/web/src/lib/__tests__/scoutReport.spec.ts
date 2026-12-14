import { describe, expect, it } from 'vitest'
import { topMaps, buildScoutReport, formatRecord, mapAdvice, topPlayers, type ScoutMap, type ScoutMatch } from '../scoutReport'

const team = (id: string) => ({ id, tag: id.toUpperCase(), name: id })
const map = (number: number, mode: string, name: string, winner: string, scores: [number, number] = [250, 200]): ScoutMap => ({
  number,
  modeId: mode,
  mode,
  modeSlot: { hp: 1, hijack: 2, snd: 3 }[mode] ?? null,
  mapId: name,
  map: name,
  mapImageUrl: null,
  homeScore: scores[0],
  awayScore: scores[1],
  winnerTeamId: winner,
})
const match = (id: string, day: number, home: string, away: string, winner: string | null, maps: ScoutMap[], over: Partial<ScoutMatch> = {}): ScoutMatch => ({
  id,
  status: 'confirmed',
  scheduledAt: `2026-12-${String(day).padStart(2, '0')}T01:00:00Z`,
  home: team(home),
  away: team(away),
  homeSeries: maps.filter((m) => m.winnerTeamId === home).length,
  awaySeries: maps.filter((m) => m.winnerTeamId === away).length,
  winnerTeamId: winner,
  forfeitTeamId: null,
  doubleForfeit: false,
  bestOf: 3,
  maps,
  ...over,
})

const matches = [
  match('old', 1, 'me', 'opp', 'me', [map(1, 'hp', 'Lotus', 'me'), map(2, 'hijack', 'Lithium', 'me')]),
  match('x', 3, 'opp', 'x', 'opp', [map(1, 'hp', 'Sentry', 'opp'), map(2, 'hijack', 'Lithium', 'x'), map(3, 'snd', 'Coal', 'opp')]),
  match('mine', 4, 'x', 'me', 'x', [map(1, 'hp', 'Munition', 'x'), map(2, 'hijack', 'Lotus', 'x')]),
  match('again', 5, 'opp', 'me', 'opp', [map(1, 'hp', 'Sentry', 'opp', [250, 180]), map(2, 'hijack', 'Lithium', 'me', [1, 3]), map(3, 'snd', 'Coal', 'opp', [6, 4])]),
  match('ff', 6, 'x', 'opp', 'x', [], { status: 'forfeit', forfeitTeamId: 'opp', homeSeries: null, awaySeries: null }),
]
const report = buildScoutReport(matches, 'me', 'opp')

describe('buildScoutReport', () => {
  it('counts both teams by mode, in series order', () => {
    expect(report.modes.map((m) => [m.name, formatRecord(m.theirs), formatRecord(m.mine)])).toEqual([
      ['hp', '2–1', '1–2'],
      ['hijack', '0–3', '2–1'],
      ['snd', '2–0', '0–1'],
    ])
  })
  it("lists maps with the opponent's most played first, and a dash for maps a team hasn't played", () => {
    expect(report.modes[0]!.maps.map((m) => [m.name, formatRecord(m.theirs), formatRecord(m.mine)])).toEqual([
      ['Sentry', '2–0', '0–1'],
      ['Lotus', '0–1', '1–0'],
      ['Munition', '–', '0–1'],
    ])
    expect(report.modes[0]!.maps.map((m) => m.scouted)).toEqual([true, true, false])
  })
  it("shows the opponent's recent results newest first, forfeits included", () => {
    expect(report.recent.map((r) => [r.id, r.label, r.score, r.opponentScore])).toEqual([
      ['ff', 'Loss · Forfeit', 0, 2],
      ['again', 'Win', 2, 1],
      ['x', 'Win', 2, 1],
      ['old', 'Loss', 0, 2],
    ])
  })
  it("shows the last meeting from the viewer's side", () => {
    expect(report.lastMeeting).toMatchObject({ id: 'again', won: false, score: 1, opponentScore: 2 })
    expect(report.lastMeeting?.maps.map((m) => [m.map, m.score, m.opponentScore, m.won])).toEqual([
      ['Sentry', 180, 250, false],
      ['Lithium', 3, 1, true],
      ['Coal', 4, 6, false],
    ])
  })
  it('has no meeting when they never played, and nothing at all without matches', () => {
    expect(buildScoutReport(matches.filter((m) => m.id === 'x'), 'me', 'opp').lastMeeting).toBeNull()
    expect(buildScoutReport([], 'me', 'opp')).toEqual({ modes: [], recent: [], lastMeeting: null })
  })
})

describe('topPlayers', () => {
  const p = (user_id: string | null, maps_played: number, kd: number) => ({ user_id, maps_played, kd, kills: 10 })
  it('ranks by K/D and skips players who left or barely played', () => {
    const list = [p('a', 10, 1.1), p('gone', 10, 2), p('sub', 1, 3), p(null, 6, 1.3), p('b', 8, 0.9)]
    expect(topPlayers(list, new Set(['a', 'b', 'sub'])).map((x) => x.user_id)).toEqual([null, 'a', 'b'])
    expect(topPlayers([], new Set())).toEqual([])
  })
})

describe('mapAdvice', () => {
  const r = (wins: number, losses: number) => ({ wins, losses })
  it('says play when you are good there and they are not, and avoid the other way around', () => {
    expect(mapAdvice(r(4, 0), r(0, 2))).toBe('play')
    expect(mapAdvice(r(2, 1), r(1, 2))).toBe('play')
    expect(mapAdvice(r(0, 2), r(4, 1))).toBe('avoid')
  })
  it('stays quiet unless both records are clear', () => {
    expect(mapAdvice(r(1, 0), r(0, 4))).toBeNull() // one game
    expect(mapAdvice(r(3, 0), r(0, 0))).toBeNull() // they never played it
    expect(mapAdvice(r(3, 2), r(0, 2))).toBeNull() // barely winning
    expect(mapAdvice(r(3, 0), r(2, 2))).toBeNull() // even
    expect(mapAdvice(r(3, 0), r(3, 0))).toBeNull() // both good
  })
})

describe('topMaps', () => {
  it('lists the maps won most often, with no "mine" side', () => {
    const alone = buildScoutReport(matches, '', 'opp')
    expect(alone.lastMeeting).toBeNull()
    expect(topMaps(alone.modes).map((m) => [m.name, formatRecord(m.record)])).toEqual([
      ['Coal', '2–0'],
      ['Sentry', '2–0'],
    ])
    expect(topMaps(alone.modes, 1)).toHaveLength(1)
  })
})
