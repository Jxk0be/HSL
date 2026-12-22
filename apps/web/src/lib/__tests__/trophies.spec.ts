import { describe, expect, it } from 'vitest'
import { seasonTrophies, type RosterSpot, type TitleDetail } from '../trophies'

const spot = (season: string, team: string, ended: string | null, left: string | null = null): RosterSpot => ({
  left_at: left,
  team: { id: team, name: team.toUpperCase(), tag: team, logo_url: null },
  season: { id: season, name: `Season ${season}`, ended_at: ended },
})
const detail = (season_id: string, team_id: string, division_name: string): TitleDetail => ({
  season_id, team_id, division_name, opponent_name: 'Ashborn', champion_series: 4, opponent_series: 2, final_at: '2026-12-22T02:00:00Z',
})
const END = '2026-12-22T03:23:00+00:00'

describe('seasonTrophies', () => {
  it('gives a trophy only for the team that won', () => {
    const titles = [{ season_id: '1', team_id: 'evap' }]
    expect(seasonTrophies([spot('1', 'snt', END)], titles, [])).toEqual([])
    const [t] = seasonTrophies([spot('1', 'evap', END)], titles, [detail('1', 'evap', 'Premier')])
    expect(t).toMatchObject({ title: 'Season 1 champion', seasonName: 'Season 1', final: { opponent: 'Ashborn', score: '4–2' } })
  })
  it('leaves out players who left before the season ended and keeps those who left after', () => {
    const titles = [{ season_id: '1', team_id: 'evap' }]
    expect(seasonTrophies([spot('1', 'evap', END, '2026-12-16T00:00:00+00:00')], titles, [])).toEqual([])
    expect(seasonTrophies([spot('1', 'evap', END, '2026-12-28T00:00:00+00:00')], titles, [])).toHaveLength(1)
  })
  it('gives one trophy per title when a player left and came back', () => {
    const spots = [spot('1', 'evap', END, '2026-12-01T00:00:00+00:00'), spot('1', 'evap', END)]
    expect(seasonTrophies(spots, [{ season_id: '1', team_id: 'evap' }], [])).toHaveLength(1)
  })
  it('lists the newest first and names the division when a season had several champions', () => {
    const titles = [{ season_id: '1', team_id: 'evap' }, { season_id: '2', team_id: 'a' }, { season_id: '2', team_id: 'b' }]
    const out = seasonTrophies([spot('1', 'evap', END), spot('2', 'b', '2027-04-01T00:00:00+00:00')], titles, [detail('2', 'b', 'Genesis')])
    expect(out.map((t) => t.title)).toEqual(['Season 2 Genesis champion', 'Season 1 champion'])
    expect(out[1]!.final).toBeNull()
  })
})
