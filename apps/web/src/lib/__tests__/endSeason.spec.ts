import { describe, expect, it } from 'vitest'
import { canEndStatus, cleanupLabel, confirmMatches, endSeasonLines, parseCleanup, parsePreview } from '../endSeason'

const raw = {
  season_id: 's1',
  name: 'Season 1',
  status: 'playoffs',
  champion: { id: 't1', name: 'Saints', tag: 'SNT', logo_url: null },
  champion_problem: null,
  unplayed_matches: 1,
  disputed_matches: 0,
  team_roles: 10,
  team_channels: 20,
  match_channels: 45,
  preseason_channels: 0,
  players: 52,
}

describe('end season', () => {
  it('parses the preview', () => {
    const p = parsePreview(raw)
    expect(p?.champions.map((c) => c.tag)).toEqual(['SNT'])
    expect(p?.matchChannels).toBe(45)
    expect(parsePreview(null)).toBeNull()
    expect(parsePreview({ ...raw, champion: null, champion_problem: 'The grand final isn’t settled yet.' })?.champions).toEqual([])
  })

  it('names each division\'s champion, once every division has one', () => {
    const champions = [
      { id: 't1', name: 'Saints', tag: 'SNT', logo_url: null, division: 'Ascension' },
      { id: 't2', name: 'Jokerz', tag: 'JKRZ', logo_url: null, division: 'Genesis' },
    ]
    const lines = endSeasonLines(parsePreview({ ...raw, champions })!)
    expect(lines.slice(0, 2)).toEqual([
      'Saints [SNT] is saved as the Season 1 Ascension champion (Hall of Champions).',
      'Jokerz [JKRZ] is saved as the Season 1 Genesis champion (Hall of Champions).',
    ])
    expect(parsePreview({ ...raw, champion: null, champions: champions.slice(0, 1) })?.champions).toEqual([])
  })

  it('needs the season name, ignoring case and outer spaces', () => {
    expect(confirmMatches('  season 1 ', 'Season 1')).toBe(true)
    expect(confirmMatches('Season', 'Season 1')).toBe(false)
    expect(confirmMatches('', '')).toBe(false)
  })

  it('only running seasons can end', () => {
    expect(canEndStatus('playoffs')).toBe(true)
    expect(canEndStatus('regular')).toBe(true)
    expect(canEndStatus('signups')).toBe(false)
    expect(canEndStatus('complete')).toBe(false)
  })

  it('says what happens', () => {
    const lines = endSeasonLines(parsePreview(raw)!)
    expect(lines[0]).toContain('Saints [SNT]')
    expect(lines.some((l) => l === '1 unplayed match will be canceled.')).toBe(true)
    expect(lines.some((l) => l.includes('disputed'))).toBe(false)
    expect(lines.at(-1)).toContain('10 team roles, 20 team text/voice channels and 45 match channels')
  })

  it('describes the cleanup', () => {
    expect(cleanupLabel(null)).toContain('No Discord cleanup')
    const c = parseCleanup({ requested_at: 'x', finished_at: '2026-12-21', running: false, attempts: 1, last_error: null, counts: { teams: 10, channels: 65, players: 52 } })
    expect(cleanupLabel(c)).toBe('Discord cleanup finished: 10 teams, 65 channels, 52 players resynced.')
    expect(cleanupLabel({ ...c!, finishedAt: null, lastError: 'team: Missing Access' })).toContain('stopped with an error')
  })
})
