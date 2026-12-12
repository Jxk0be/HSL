import { describe, expect, it } from 'vitest'
import { GOALS, goalLine, goalOf, parseTarget, suggestDescription } from '../achievementGoals'

describe('parseTarget', () => {
  it('takes whole numbers, with or without commas', () => {
    expect(parseTarget('kills', ' 1,000 ')).toEqual({ value: 1000 })
    expect(parseTarget('kills_in_map', '30')).toEqual({ value: 30 })
  })
  it('takes decimals only for K/D', () => {
    expect(parseTarget('kd_in_map', '1.75')).toEqual({ value: 1.75 })
    expect(parseTarget('kd_in_map', '1.755')).toHaveProperty('problem')
    expect(parseTarget('kills', '1.5')).toHaveProperty('problem')
  })
  it('refuses empty, zero, negative, text and huge values', () => {
    for (const raw of ['', '0', '-3', 'ten', '1e3', '1000001']) expect(parseTarget('kills', raw), raw).toHaveProperty('problem')
  })
})

describe('suggestDescription', () => {
  it('writes the challenge from the goal', () => {
    expect(suggestDescription('kills_in_map', 30, 'Hardpoint', null)).toBe('30 kills in one Hardpoint map')
    expect(suggestDescription('kd_in_map', 2, null, null)).toBe('2.0 K/D or better in one map (10+ kills)')
    expect(suggestDescription('kills', 1000, null, null)).toBe('1,000 league kills')
    expect(suggestDescription('match_win_streak', 3, null, null)).toBe('Win 3 league matches in a row')
    expect(suggestDescription('eights_peak_elo', 1200, null, null)).toBe('Reach 1,200 Elo in 8s')
  })
  it('reads right for a target of 1', () => {
    expect(suggestDescription('maps_played', 1, null, null)).toBe('Play a league map')
    expect(suggestDescription('sweeps', 1, null, null)).toBe('Win a match without losing a map')
    expect(suggestDescription('eights_wins', 1, null, null)).toBe('Win an 8s game')
    expect(suggestDescription('seasons_played', 1, null, null)).toBe('Play in an HSL season')
    expect(suggestDescription('mvps', 1, null, null)).toBe('Be the match MVP')
  })
  it('adds the season', () => {
    expect(suggestDescription('map_wins', 10, 'Hijack', 'Season 2')).toBe('Win 10 Hijack maps in Season 2')
    expect(suggestDescription('championships', 1, null, 'Season 2')).toBe('Win Season 2')
  })
  it('covers every goal within the 200-character limit, except by-hand ones', () => {
    for (const g of GOALS) {
      const text = suggestDescription(g.metric, 1_000_000, g.mode ? 'Search & Destroy' : null, g.season ? 'Season 12' : null)
      if (g.metric === 'manual') expect(text).toBe('')
      else expect(text.length, g.metric).toBeGreaterThan(2)
      expect(text.length).toBeLessThanOrEqual(200)
    }
  })
})

describe('goalLine', () => {
  it('shows the saved goal', () => {
    expect(goalLine('kills_in_map', 30, 'Hardpoint', 'Season 1')).toBe('Kills in one map: 30 · Hardpoint · Season 1')
    expect(goalLine('manual', 1, null, null)).toBe('Given by hand by Staff')
  })
  it('still shows a goal the site does not know yet', () => {
    expect(goalOf('new_metric').label).toBe('new_metric')
  })
})
