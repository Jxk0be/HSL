import { describe, expect, it } from 'vitest'
import { compareLines, compareRows, headToHead, type HistoryLine } from '../comparePlayers'
import { EMPTY_BREAKDOWN, type Breakdown } from '../playerStats'

const bd = (c: Partial<Breakdown['career']>): Breakdown => ({ ...EMPTY_BREAKDOWN, career: { ...EMPTY_BREAKDOWN.career, ...c } })
const h = (matchId: string, won: boolean | null, kills = 10, deaths = 10): HistoryLine => ({ matchId, scheduledAt: `2026-12-0${matchId.length}T00:00:00Z`, won, kills, deaths, maps: 2 })

describe('compareRows', () => {
  it('marks the better side and lower deaths as better', () => {
    const rows = compareRows(bd({ maps: 10, kills: 200, deaths: 100, map_wins: 6 }), bd({ maps: 10, kills: 150, deaths: 150, map_wins: 4 }))
    const by = Object.fromEntries(rows.map((r) => [r.label, r]))
    expect(by['K/D']).toMatchObject({ a: '2.00', b: '1.00', better: 'a' })
    expect(by['Deaths']).toMatchObject({ better: 'a', share: 0.6 }) // 100 vs 150 deaths: a has fewer, so the bigger part
    expect(by['Map win %']).toMatchObject({ a: '60%', b: '40%' })
  })
  it('shows dashes for a player with no maps', () => {
    const rows = compareRows(bd({ maps: 4, kills: 40, deaths: 30 }), bd({}))
    expect(rows[0]).toMatchObject({ b: '—', better: null, share: null })
  })
})

describe('compareLines', () => {
  it('lists every mode either played, most maps first', () => {
    const l = (name: string, maps: number) => ({ name, maps, kills: 1, deaths: 1, wins: 0 })
    expect(compareLines([l('HP', 2)], [l('SnD', 5), l('HP', 1)]).map((x) => x.name)).toEqual(['SnD', 'HP'])
  })
})

describe('headToHead', () => {
  it('splits opponents from teammates', () => {
    const r = headToHead([h('a', true, 30, 20), h('bb', false), h('ccc', true), h('d', null)], [h('a', false, 20, 30), h('bb', false), h('ccc', false)])
    expect(r.against.map((m) => m.matchId)).toEqual(['ccc', 'a'])
    expect(r.wins).toEqual({ a: 2, b: 0 })
    expect(r.together.map((m) => m.matchId)).toEqual(['bb'])
    expect(r.totals.a).toEqual({ kills: 40, deaths: 30 })
  })
})
