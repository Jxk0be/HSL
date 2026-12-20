import { describe, expect, it } from 'vitest'
import {
  assessAll,
  breakdownBy,
  matchesSearch,
  percentileOf,
  poolMinMaps,
  recordsOf,
  sampleOf,
  seasonRows,
  signed,
  sortAnalysis,
  teamHistory,
  totalsOf,
  trendOf,
  weekPoints,
  type AnalysisRow,
  type Career,
  type CareerLine,
  type CareerMatch,
} from '../analysis'

const row = (over: Partial<AnalysisRow>): AnalysisRow => ({
  player_key: 'k',
  user_id: null,
  kind: 'player',
  name: 'Player',
  activision_id: null,
  discord_username: null,
  avatar_url: null,
  calling_card: null,
  aliases: [],
  team_id: null,
  team_name: null,
  team_tag: null,
  team_logo_url: null,
  team_names: [],
  seasons: 1,
  maps: 10,
  kills: 100,
  deaths: 100,
  kd: 1,
  map_wins: 5,
  win_pct: 50,
  matches: 4,
  series_wins: 2,
  series_losses: 2,
  mvps: 0,
  championships: 0,
  recent_maps: 10,
  recent_kills: 100,
  recent_deaths: 100,
  last_played: null,
  hidden: false,
  hidden_reason: null,
  ...over,
})

describe('percentiles and samples', () => {
  it('counts ties as half', () => {
    expect(percentileOf(2, [1, 2, 3, 4])).toBe(38)
    expect(percentileOf(5, [1, 2, 3, 4])).toBe(100)
    expect(percentileOf(0, [1, 2])).toBe(0)
    expect(percentileOf(1, [])).toBe(50)
  })
  it('uses the leaderboard bar for the pool', () => {
    expect(poolMinMaps([{ maps: 3 }, { maps: 1 }])).toBe(2)
    expect(poolMinMaps([{ maps: 40 }])).toBe(5)
    expect(poolMinMaps([])).toBe(1)
  })
  it('flags small samples', () => {
    expect(sampleOf(2)).toBe('too_small')
    expect(sampleOf(4)).toBe('small')
    expect(sampleOf(10)).toBe('ok')
  })
})

describe('trend', () => {
  it('compares the last maps with everything before, from sums', () => {
    // 20 maps: earlier 10 maps 100–100 (1.00), last 10 maps 150–100 (1.50).
    const t = trendOf({ maps: 20, kills: 250, deaths: 200, recent_maps: 10, recent_kills: 150, recent_deaths: 100 })
    expect(t).toMatchObject({ direction: 'up', delta: 0.5, recentKd: 1.5, earlierKd: 1 })
    expect(trendOf({ maps: 20, kills: 200, deaths: 200, recent_maps: 10, recent_kills: 95, recent_deaths: 100 })?.direction).toBe('steady')
    expect(trendOf({ maps: 20, kills: 150, deaths: 200, recent_maps: 10, recent_kills: 50, recent_deaths: 100 })?.direction).toBe('down')
  })
  it('needs enough maps on both sides', () => {
    expect(trendOf({ maps: 12, kills: 1, deaths: 1, recent_maps: 10, recent_kills: 1, recent_deaths: 1 })).toBeNull()
    expect(trendOf({ maps: 5, kills: 1, deaths: 1, recent_maps: 5, recent_kills: 1, recent_deaths: 1 })).toBeNull()
  })
})

describe('assessAll', () => {
  const rows = [
    row({ player_key: 'ace', kills: 200, deaths: 100, win_pct: 80 }),
    row({ player_key: 'good', kills: 130, deaths: 100, win_pct: 60 }),
    row({ player_key: 'mid', kills: 100, deaths: 100, win_pct: 50 }),
    row({ player_key: 'low', kills: 70, deaths: 100, win_pct: 30 }),
    row({ player_key: 'new', maps: 4, kills: 60, deaths: 20, win_pct: 75, recent_maps: 4, recent_kills: 60, recent_deaths: 20 }),
    row({ player_key: 'tiny', maps: 2, kills: 40, deaths: 10, win_pct: 100, recent_maps: 2, recent_kills: 40, recent_deaths: 10 }),
  ]
  const a = assessAll(rows)

  it('suggests tiers in plain words, never divisions or actions', () => {
    expect(a.get('ace')).toMatchObject({ tier: 'top', suggestion: 'Stats suggest a top-tier player.', rank: 1 })
    expect(a.get('low')?.tier).toBe('lower')
    for (const x of a.values()) {
      expect(x.suggestion).not.toMatch(/division|move|promote|demote/i)
      expect(x.reasons).toHaveLength(4)
    }
  })
  it('flags small samples and gives no tier below the minimum', () => {
    expect(a.get('new')?.sample).toBe('small')
    expect(a.get('new')?.suggestion).toBe('Early stats suggest a top-tier player (only 4 maps, so treat this lightly).')
    expect(a.get('new')?.reasons[2]).toBe('Only 4 maps played: a small sample.')
    expect(a.get('tiny')).toMatchObject({ tier: 'unknown', score: null, rank: null, suggestion: 'Only 2 maps: too few to suggest a tier.' })
  })
  it('explains the K/D percentile against the pool', () => {
    // Pool = players with 5+ maps (half of 10): ace, good, mid, low.
    expect(a.get('ace')?.reasons[0]).toBe('K/D 2.00: higher than 88% of the 4 players with 5+ maps (top 12%).')
    expect(a.get('mid')?.reasons[3]).toBe('Trend: not enough maps to tell yet.')
  })
  it('ranks pool players with a tier only', () => {
    expect([...a.values()].filter((x) => x.rank != null)).toHaveLength(4)
    expect(a.get('ace')?.rankedOf).toBe(4)
    expect(a.get('new')?.rank).toBeNull()
  })
})

describe('search and sort', () => {
  const r = row({ name: 'Face#123', aliases: ['FaceOld'], team_names: ['Saints [SNT]'], team_tag: 'SNT', discord_username: 'facey' })
  it('searches names, earlier names, Discord and teams', () => {
    for (const q of ['face#', 'faceold', 'saints', 'snt', 'FACEY', '']) expect(matchesSearch(r, q)).toBe(true)
    expect(matchesSearch(r, 'nobody')).toBe(false)
  })
  it('sorts by computed K/D and puts players without a tier last', () => {
    const rows = [row({ player_key: 'a', name: 'A', kills: 10, deaths: 10 }), row({ player_key: 'b', name: 'B', kills: 30, deaths: 10, maps: 1 })]
    const as = assessAll(rows)
    expect(sortAnalysis(rows, 'kd', 'desc', as).map((x) => x.player_key)).toEqual(['b', 'a'])
    expect(sortAnalysis(rows, 'tier', 'desc', as).map((x) => x.player_key)).toEqual(['a', 'b'])
    expect(sortAnalysis(rows, 'name', 'asc', as).map((x) => x.player_key)).toEqual(['a', 'b'])
  })
})

// ---- Career page ----
const line = (over: Partial<CareerLine>): CareerLine => ({
  match_id: 'm1', season_id: 's1', week: 1, scheduled_at: '2026-11-20T00:00:00Z', map_number: 1,
  mode: 'Hardpoint', map: 'Lotus', team_id: 't1', won: true, kills: 20, deaths: 10, ...over,
})
const match = (over: Partial<CareerMatch>): CareerMatch => ({
  match_id: 'm1', season_id: 's1', week: 1, stage: 'regular', bracket_slot: null, best_of: 3,
  scheduled_at: '2026-11-20T00:00:00Z', team_id: 't1', opponent_id: 't2', team_series: 2, opponent_series: 1,
  won: true, mvp: false, ...over,
})
const career: Career = {
  player: { player_key: 'u', user_id: 'u', kind: 'player', name: 'P', activision_id: null, discord_username: null, avatar_url: null, calling_card: null, aliases: [], hidden_reason: null },
  lines: [
    line({ map_number: 1, kills: 30, deaths: 10 }),
    line({ map_number: 2, kills: 10, deaths: 30, won: false, mode: 'Hijack' }),
    line({ match_id: 'm2', week: 2, scheduled_at: '2026-11-27T00:00:00Z', kills: 25, deaths: 5 }),
    line({ match_id: 'm3', season_id: 's2', team_id: 't3', scheduled_at: '2027-02-01T00:00:00Z', kills: 10, deaths: 20, won: false }),
  ],
  matches: [
    match({}),
    match({ match_id: 'm2', week: 2, scheduled_at: '2026-11-27T00:00:00Z', mvp: true }),
    match({ match_id: 'm3', season_id: 's2', team_id: 't3', scheduled_at: '2027-02-01T00:00:00Z', won: false }),
  ],
  teams: [
    { id: 't1', name: 'One', tag: 'ONE', logo_url: null, season_id: 's1', status: 'approved' },
    { id: 't3', name: 'Three', tag: 'THR', logo_url: null, season_id: 's2', status: 'approved' },
  ],
  roster: [{ season_id: 's2', team_id: 't3', role: 'starter', joined_at: null, left_at: null, is_emergency: false, is_captain: true, is_co_captain: false, source: 'roster' }],
  seasons: [
    { id: 's1', name: 'Season 1', status: 'complete', starts_on: '2026-11-16', champion_team_ids: ['t1'], champion: true, rank: 3, ranked_of: 20, min_maps: 5 },
    { id: 's2', name: 'Season 2', status: 'regular', starts_on: '2027-01-11', champion_team_ids: [], champion: false, rank: null, ranked_of: 10, min_maps: 2 },
  ],
}

describe('career aggregation', () => {
  it('sums lines, never averages averages', () => {
    const t = totalsOf(career.lines, career.matches)
    expect(t).toEqual({ maps: 4, kills: 75, deaths: 65, map_wins: 2, matches: 3, wins: 2, losses: 1, mvps: 1 })
  })
  it('builds season rows with the change from the season before', () => {
    const rows = seasonRows(career)
    expect(rows.map((r) => r.kd)).toEqual([1.44, 0.5])
    expect(rows[1]?.kdChange).toBe(-0.94)
    expect(rows[0]?.kdChange).toBeNull()
    expect(rows[1]?.teams.map((t) => t.tag)).toEqual(['THR'])
  })
  it('labels weeks by season when several are shown', () => {
    expect(weekPoints(career.lines, career.seasons).map((p) => p.label)).toEqual(['S1 W1', 'S1 W2', 'S2 W1'])
    expect(weekPoints(career.lines.slice(0, 3), career.seasons).map((p) => p.label)).toEqual(['W1', 'W2'])
  })
  it('breaks down by mode and map', () => {
    expect(breakdownBy(career.lines, 'mode')).toEqual([
      { name: 'Hardpoint', maps: 3, kills: 65, deaths: 35, wins: 2 },
      { name: 'Hijack', maps: 1, kills: 10, deaths: 30, wins: 0 },
    ])
  })
  it('finds career records', () => {
    const r = recordsOf(career.lines, career.matches)
    expect(r.mostKillsMap?.kills).toBe(30)
    expect(r.mostKillsMatch?.match_id).toBe('m1')
    expect(r.bestMatchKd?.match_id).toBe('m2')
  })
  it('lists team history from stats and roster spots', () => {
    expect(teamHistory(career).map((s) => [s.season.id, s.team.tag, s.maps, s.roster?.is_captain ?? null])).toEqual([
      ['s1', 'ONE', 3, null],
      ['s2', 'THR', 1, true],
    ])
  })
  it('formats signed changes', () => {
    expect(signed(0.12)).toBe('+0.12')
    expect(signed(-0.5)).toBe('−0.50')
    expect(signed(0)).toBe('±0.00')
  })
})
