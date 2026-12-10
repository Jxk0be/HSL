import { describe, expect, it } from 'vitest'
import {
  describeMismatch,
  emptyMap,
  fromSubmission,
  kd,
  mapsNeeded,
  parsePastedRow,
  parseStat,
  screenshotPath,
  seriesState,
  seriesWinner,
  slotModes,
  toPayload,
  validateReport,
  type ReportMap,
} from '../reporting'

function filledMap(homeScore: number, awayScore: number, n: number, shots = true): ReportMap {
  return { ...emptyMap(), modeId: 'mode', mapId: 'map', homeScore, awayScore, screenshots: shots ? [screenshotPath('M', 'H', n, 1)] : [] }
}

describe('seriesState and mapsNeeded', () => {
  it('counts map wins and when the series was decided (best-of-3)', () => {
    const s = seriesState([
      { homeScore: 250, awayScore: 200 },
      { homeScore: 3, awayScore: 4 },
      { homeScore: 6, awayScore: 5 },
    ])
    expect(s).toEqual({ home: 2, away: 1, decidedAt: 2, finished: true })
  })

  it('shows 2 maps to start, a third while undecided, never more than 3', () => {
    expect(mapsNeeded([])).toBe(2)
    expect(mapsNeeded([{ homeScore: 1, awayScore: 0 }, { homeScore: 0, awayScore: 1 }])).toBe(3)
    expect(mapsNeeded([{ homeScore: 1, awayScore: 0 }, { homeScore: 1, awayScore: 0 }])).toBe(2)
    expect(
      mapsNeeded([
        { homeScore: 1, awayScore: 0 },
        { homeScore: 0, awayScore: 1 },
        { homeScore: 1, awayScore: 0 },
      ]),
    ).toBe(3)
  })
})

describe('slotModes', () => {
  it('lists the fixed mode for each map number, active modes only', () => {
    const modes = [
      { id: 'snd', name: 'Search & Destroy', active: true, seriesSlot: 3 },
      { id: 'hp', name: 'Hardpoint', active: true, seriesSlot: 1 },
      { id: 'old', name: 'Control', active: false, seriesSlot: 2 },
    ]
    expect(slotModes(modes).map((m) => m?.id ?? null)).toEqual(['hp', null, 'snd'])
  })
  it("follows a match's own order (a best-of-7 final: HP, S&D, Hijack, HP, S&D, Hijack, S&D)", () => {
    const modes = [
      { id: 'hp', active: true, seriesSlot: 1 },
      { id: 'hj', active: true, seriesSlot: 2 },
      { id: 'snd', active: true, seriesSlot: 3 },
    ]
    expect(slotModes(modes, 7, [1, 3, 2, 1, 3, 2, 3]).map((m) => m?.id ?? null)).toEqual(['hp', 'snd', 'hj', 'hp', 'snd', 'hj', 'snd'])
    expect(slotModes(modes, 3, [1, 3, 2]).map((m) => m?.id ?? null)).toEqual(['hp', 'snd', 'hj'])
  })
})

describe('validateReport', () => {
  it('accepts a complete 2-0 or 2-1, with or without screenshots', () => {
    expect(validateReport([filledMap(250, 200, 1), filledMap(6, 3, 2)])).toEqual([])
    expect(validateReport([filledMap(250, 200, 1, false), filledMap(3, 4, 2, false), filledMap(6, 2, 3, false)])).toEqual([])
  })

  it('flags unfinished series, ties, missing picks and maps after the decider', () => {
    const tie = filledMap(5, 5, 2)
    const blank = { ...filledMap(100, 250, 3), modeId: '', mapId: '' }
    const issues = validateReport([filledMap(250, 200, 1), tie, blank])
    expect(issues.map((i) => i.message)).toEqual(
      expect.arrayContaining([
        'The series isn’t finished: one team needs 2 map wins.',
        'A map can’t end in a tie.',
        'Choose a mode.',
        'Choose a map.',
      ]),
    )

    const extra = validateReport([filledMap(1, 0, 1), filledMap(1, 0, 2), filledMap(1, 0, 3)])
    expect(extra).toContainEqual({ map: 2, message: 'This map was played after the series was decided. Remove it.' })
    expect(validateReport([filledMap(1, 0, 1)]).map((i) => i.message)).toContain('A series is 2 to 3 maps.')
  })

  it('requires each map number’s fixed mode', () => {
    const fixed = [{ id: 'hp', name: 'Hardpoint' }, null, null]
    expect(validateReport([filledMap(250, 200, 1), filledMap(6, 3, 2)], fixed)).toContainEqual({ map: 0, message: 'Map 1 is always Hardpoint.' })
    expect(validateReport([{ ...filledMap(250, 200, 1), modeId: 'hp' }, filledMap(6, 3, 2)], fixed)).toEqual([])
  })

  it('caps screenshots per map', () => {
    const m = filledMap(250, 200, 1)
    m.screenshots = Array.from({ length: 7 }, (_, i) => screenshotPath('M', 'H', 1, i))
    expect(validateReport([m, filledMap(1, 0, 2)]).map((i) => i.message)).toContain('At most 6 screenshots.')
  })
})

describe('seriesWinner', () => {
  const home = { name: 'Alpha' }
  const away = { name: 'Bravo' }
  it('names the winner with their score first once decided', () => {
    expect(seriesWinner([filledMap(1, 0, 1), filledMap(0, 1, 2), filledMap(0, 1, 3)], home, away)).toBe('Bravo 2–1')
    expect(seriesWinner([filledMap(1, 0, 1), filledMap(1, 0, 2)], home, away)).toBe('Alpha 2–0')
    expect(seriesWinner([filledMap(1, 0, 1), filledMap(0, 1, 2)], home, away)).toBeNull()
  })
})

describe('input helpers', () => {
  it('parses stats and pasted spreadsheet rows', () => {
    expect(parseStat('')).toBeNull()
    expect(parseStat(' 12 ')).toBe(12)
    expect(parseStat('3,400')).toBe(3400)
    expect(parseStat('1.5')).toBeUndefined()
    expect(parsePastedRow('24\t18\t3,400')).toEqual([24, 18, 3400])
    expect(parsePastedRow('24 18 3400')).toEqual([24, 18, 3400])
    expect(parsePastedRow('24\tabc')).toBeNull()
  })

  it('formats K/D', () => {
    expect(kd(30, 20)).toBe('1.50')
    expect(kd(5, 0)).toBe('5.00')
    expect(kd(null, 3)).toBe('—')
  })

  it('round-trips a stored submission and sends no player stats', () => {
    const maps = [filledMap(250, 200, 1), filledMap(6, 3, 2, false), filledMap(250, 100, 3)]
    const payload = toPayload(maps)
    expect(payload.maps.every((m) => !('players' in m))).toBe(true)
    const back = fromSubmission({
      maps: payload.maps.map(({ number, mode_id, map_id, home_score, away_score }) => ({ number, mode_id, map_id, home_score, away_score })),
      screenshot_paths: payload.maps.flatMap((m) => m.screenshots),
    })
    expect(back).toEqual(maps)
  })

  it('describes mismatches without values', () => {
    expect(describeMismatch({ map_number: 1, kind: 'map_score', field: 'home_score', player: null, resolved: false })).toBe('Map 1: home score')
    expect(describeMismatch({ map_number: 3, kind: 'map_score', field: 'played', player: null, resolved: false })).toBe('Map 3: whether it was played')
  })
})

describe('forfeitScore', () => {
  it('gives the winner a 2–0 (best of 3) and the forfeiting team 0', async () => {
    const { forfeitScore } = await import('../reporting')
    const m = { forfeitTeamId: 'b', doubleForfeit: false }
    expect(forfeitScore(m, 'a')).toBe(2)
    expect(forfeitScore(m, 'b')).toBe(0)
  })
  it('gives both teams 0 in a double forfeit', async () => {
    const { forfeitScore } = await import('../reporting')
    const m = { forfeitTeamId: null, doubleForfeit: true }
    expect(forfeitScore(m, 'a')).toBe(0)
    expect(forfeitScore(m, 'b')).toBe(0)
  })
})

describe('seriesScore', () => {
  const base = { home: { id: 'h' }, away: { id: 'a' }, homeSeries: null, awaySeries: null, forfeitTeamId: null, doubleForfeit: false }
  it('shows a forfeit as 2–0 for the team that did not forfeit', async () => {
    const { seriesScore } = await import('../reporting')
    const m = { ...base, status: 'forfeit', forfeitTeamId: 'h' }
    expect([seriesScore(m, 'home'), seriesScore(m, 'away')]).toEqual([0, 2])
  })
  it('shows a double forfeit as 0–0 and a played series as stored', async () => {
    const { seriesScore } = await import('../reporting')
    expect(seriesScore({ ...base, status: 'forfeit', doubleForfeit: true }, 'away')).toBe(0)
    const played = { ...base, status: 'confirmed', homeSeries: 2, awaySeries: 1 }
    expect([seriesScore(played, 'home'), seriesScore(played, 'away')]).toEqual([2, 1])
    expect(seriesScore({ ...base, status: 'scheduled' }, 'home')).toBe(0)
  })
})
