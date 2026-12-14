import { describe, expect, it } from 'vitest'
import {
  casterShotPath,
  emptySheet,
  fromStoredSheet,
  isNewPlayer,
  kd,
  newPlayer,
  sheetMapCount,
  sheetWarnings,
  toSheetPayload,
  validateSheet,
  type Sheet,
  type StatLine,
} from '../casterStats'

const line = (key: string, kills: number | null, deaths: number | null): StatLine => ({ key, name: key, kills, deaths })

function sample(): Sheet {
  const s = emptySheet(2)
  s.maps[0]!.home = [line('11111', 30, 20), line('22222', 22, 25), line('33333', 10, 12), line('44444', 8, 9)]
  s.maps[0]!.away = [line('55555', 18, 20), line('66666', 20, 20), line('77777', 15, 18), line('88888', 12, 14)]
  return s
}

describe('newPlayer', () => {
  it('tidies the typed name and gives the same key however it is typed', () => {
    expect(newPlayer('  Big   Mike ')).toEqual({ key: 'new:big mike', name: 'Big Mike' })
    expect(newPlayer('BIG MIKE')?.key).toBe('new:big mike')
    expect(newPlayer('x')).toBeNull()
    expect(newPlayer('x'.repeat(41))).toBeNull()
  })
  it('sends the name only for people added by name, and counts them like anyone else', () => {
    const s = sample()
    s.maps[0]!.home[3] = { ...newPlayer('Big Mike')!, kills: 8, deaths: 9 }
    expect(validateSheet(s)).toEqual([])
    const players = toSheetPayload(s).maps[0]!.players
    expect(players[3]).toEqual({ key: 'new:big mike', name: 'Big Mike', side: 'home', kills: 8, deaths: 9 })
    expect(players[0]).not.toHaveProperty('name')
    s.maps[0]!.away[0] = { ...newPlayer('big mike')!, kills: 1, deaths: 1 }
    expect(validateSheet(s).map((i) => i.message)).toContain('A player is listed twice on this map.')
    expect(isNewPlayer('11111')).toBe(false)
  })
})

describe('validateSheet', () => {
  it('accepts a full map and ignores blank maps', () => {
    expect(validateSheet(sample())).toEqual([])
  })

  it('flags missing players, numbers, duplicates and limits', () => {
    const s = sample()
    s.maps[0]!.home[0] = line('', 5, 5)
    s.maps[0]!.home[1] = line('22222', null, 3)
    s.maps[0]!.away[0] = line('33333', 301, 0)
    const messages = validateSheet(s).map((i) => i.message)
    expect(messages).toEqual(
      expect.arrayContaining([
        'Choose a player for every row with numbers.',
        'Enter kills and deaths for every player.',
        'Kills and deaths go up to 300.',
        'A player is listed twice on this map.',
      ]),
    )
  })

  it('needs at least one player per side once a map has stats', () => {
    const s = emptySheet(1)
    s.maps[0]!.home[0] = line('11111', 1, 1)
    expect(validateSheet(s)).toContainEqual({ map: 1, message: 'Enter at least one player for each team.' })
  })
})

describe('payload and warnings', () => {
  it('sends only maps with stats, with sides, and warns on short sides', () => {
    const s = sample()
    s.maps[1]!.home[0] = line('11111', 9, 4)
    s.maps[1]!.away[0] = line('55555', 5, 9)
    const p = toSheetPayload(s)
    expect(p.maps.map((m) => [m.number, m.players.length])).toEqual([
      [1, 8],
      [2, 2],
    ])
    expect(p.maps[1]!.players[1]).toEqual({ key: '55555', side: 'away', kills: 5, deaths: 9 })
    expect(sheetWarnings(s)).toEqual(['Map 2 has 1 and 1 players (4 each expected).'])
    expect(sheetMapCount(s)).toBe(2)
  })

  it('warns when one team’s kills don’t fit the other team’s deaths', () => {
    const s = emptySheet(1)
    // A real sheet where face was saved with another player's 13/20 instead of 24/13.
    s.maps[0]!.home = [line('oracle', 13, 20), line('chun', 14, 24), line('sanford', 8, 26), line('hank', 16, 23)]
    s.maps[0]!.away = [line('face', 13, 20), line('oki', 22, 15), line('nemo', 23, 12), line('wilt', 21, 11)]
    expect(sheetWarnings(s, { home: 'LJ', away: 'SNT' })).toEqual([
      'Map 1: LJ has 51 kills but SNT has 58 deaths. Check the numbers for a typo.',
      'Map 1: SNT has 79 kills but LJ has 93 deaths. Check the numbers for a typo.',
    ])
    s.maps[0]!.away[0] = line('face', 24, 13)
    expect(sheetWarnings(s)).toEqual([])
    s.maps[0]!.away[0] = line('face', 29, 13) // more kills than deaths can't happen
    expect(sheetWarnings(s)).toHaveLength(1)
  })

  it('round-trips a stored sheet, padding to 4 rows a side', () => {
    const back = fromStoredSheet(
      {
        notes: 'GG',
        screenshots: { '1': [casterShotPath('M', 1, 'a')] },
        lines: [
          { map_number: 1, side: 'home', key: '11111', name: 'Ace', kills: 30, deaths: 20 },
          { map_number: 1, side: 'away', key: '55555', name: 'Bee', kills: 18, deaths: 31 },
        ],
      },
      2,
    )
    expect(back.maps).toHaveLength(2)
    expect(back.maps[0]!.home).toHaveLength(4)
    expect(back.maps[0]!.home[0]).toEqual({ key: '11111', name: 'Ace', kills: 30, deaths: 20 })
    expect(back.maps[0]!.screenshots).toEqual(['casters/M/map1-a.webp'])
    expect(back.notes).toBe('GG')
  })

  it('computes K/D with zero deaths as kills', () => {
    expect(kd(12, 0)).toBe('12.00')
    expect(kd(10, 4)).toBe('2.50')
    expect(kd(null, 4)).toBe('—')
  })
})
