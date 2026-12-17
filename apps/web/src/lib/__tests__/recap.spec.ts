import { describe, expect, it } from 'vitest'
import { finishText, playerRecap, teamRecap } from '../recap'
import { EMPTY_BREAKDOWN } from '../playerStats'

const standing = { team_id: 't', rank: 2, wins: 6, losses: 2, maps_won: 13, maps_lost: 6 }

describe('finishText', () => {
  it('reads the finish', () => {
    expect(finishText(standing, false, false)).toBe('Finished 2nd')
    expect(finishText(standing, false, true)).toBe('Sitting 2nd')
    expect(finishText(standing, true, false)).toBe('Champions')
    expect(finishText({ ...standing, wins: 0, losses: 0 }, false, true)).toBeNull()
  })
})

describe('playerRecap', () => {
  it('builds tiles with ranks and the highlights', () => {
    const line = { season_id: 's', team_id: 't', team_name: 'Saints', team_tag: 'SNT', maps_played: 12, kills: 300, deaths: 200, map_wins: 8, win_pct: 66.7 }
    const map = (name: string, maps: number, kills: number) => ({ name, maps, kills, deaths: 50, wins: 1 })
    const r = playerRecap({
      line,
      breakdown: {
        ...EMPTY_BREAKDOWN,
        career: { ...EMPTY_BREAKDOWN.career, matches: 6, wins: 4, losses: 2, mvps: 2 },
        maps: [map('Lotus', 5, 100), map('Coal', 3, 120)],
        modes: [map('Hardpoint', 6, 150)],
        best_match: { match_id: 'm', kills: 70, deaths: 30, maps: 2, won: true, scheduled_at: '', opponent: 'EVAP' },
      },
      ranks: { of: 20, kd: 3, kills: 1 },
      standing,
      champion: false,
      running: false,
      playoff: null,
    })
    expect(r.tiles.map((t) => [t.label, t.value, t.hint])).toEqual([
      ['K/D', '1.50', '3rd of 20'],
      ['Kills', '300', '1st of 20'],
      ['Maps', '12', undefined],
      ['Map win %', '67%', '8 won'],
      ['Series', '4–2', undefined],
      ['MVPs', '2', 'best K/D in the match'],
    ])
    expect(r.highlights.map((h) => [h.title, h.value])).toEqual([
      ['Best match', '2.33'],
      ['Most played map', 'Lotus'],
      ['Best map', 'Coal'],
      ['Best mode', 'Hardpoint'],
      ['Team', 'Finished 2nd'],
    ])
  })
})

describe('teamRecap', () => {
  it('names the top fragger and the best and toughest maps', () => {
    const p = (key: string, maps: number, kills: number, deaths: number) => ({ key, userId: key, name: key, avatarUrl: null, maps, kills, deaths })
    const r = teamRecap({
      standing: { ...standing, last5: [] },
      teams: 10,
      champion: false,
      running: false,
      players: [p('a', 10, 200, 100), p('b', 10, 250, 200), p('c', 1, 40, 5)],
      maps: [{ name: 'Lotus', mode: 'Hardpoint', wins: 3, losses: 0 }, { name: 'Coal', mode: 'S&D', wins: 0, losses: 3 }],
    })
    expect(r.tiles[0]).toEqual({ label: 'Finish', value: '2nd', hint: 'of 10' })
    expect(r.highlights.map((h) => [h.title, h.value])).toEqual([
      ['Top fragger', 'a'],
      ['Most kills', 'b'],
      ['Best map', 'Lotus'],
      ['Toughest map', 'Coal'],
    ])
  })
})
