import { describe, expect, it } from 'vitest'
import { EMPTY_RECORDS, recordBoards, teamBoards } from '../records'

const player = { ord: 1, player_key: 'k', user_id: 'u1', name: 'Ace#1', avatar_url: null }

describe('recordBoards', () => {
  const r = {
    ...EMPTY_RECORDS,
    kills_map: [{ ...player, kills: 60, deaths: 23, map_name: 'Lotus', mode_name: 'Hijack', match_id: 'm1', scheduled_at: '', team_tag: 'EVAP', opponent_tag: 'SNT', season_name: 'Season 1' }],
    kd_total: [{ ...player, user_id: null, player_key: 'i:1', kills: 30, deaths: 0, maps: 10 }],
  }
  it('writes each line and links people with an account', () => {
    const [map] = recordBoards(r, true)
    expect(map!.lines[0]).toMatchObject({ value: '60', to: '/players/u1', matchId: 'm1', detail: 'Lotus Hijack · EVAP vs SNT · 23 deaths · Season 1' })
    const kd = recordBoards(r, true).find((b) => b.key === 'kd_total')!
    expect(kd.lines[0]).toMatchObject({ value: '30.00', to: null })
  })
  it('drops the season name and all-time-only boards for one season', () => {
    const boards = recordBoards(r, false)
    expect(boards.find((b) => b.key === 'kills_season')).toBeUndefined()
    expect(boards[0]!.lines[0]!.detail).toBe('Lotus Hijack · EVAP vs SNT · 23 deaths')
  })
})

describe('teamBoards', () => {
  it('shows streaks and records with team logos', () => {
    const t = { ord: 1, team_id: 't', team_name: 'Evaporate', team_tag: 'EVAP', team_logo_url: null, season_name: 'Season 1' }
    const [streak, season] = teamBoards({ ...EMPTY_RECORDS, win_streak: [{ ...t, wins: 6 }], team_season: [{ ...t, wins: 6, losses: 2, maps_won: 14, maps_lost: 4 }] }, false)
    expect(streak!.lines[0]).toMatchObject({ value: '6', to: '/teams/t', detail: '6 series won in a row' })
    expect(season!.lines[0]).toMatchObject({ value: '6–2', detail: 'maps 14–4' })
  })
})
