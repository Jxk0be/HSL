import { describe, expect, it } from 'vitest'
import { aliasKey, fillFromBoard, nameScore, scoreWarning, wrongMapWarning, type Board, type BoardTeam, type SideRoster } from '../scoreboard'

const team = (name: string, score: number, rows: [string, number | null, number | null][]): BoardTeam => ({
  name,
  score,
  players: rows.map(([n, kills, deaths]) => ({ name: n, kills, deaths })),
})
const side = (tag: string, name: string, players: string[]): SideRoster => ({ tag, name, roster: players.map((p) => ({ key: p, name: p })) })

// Real boards and rosters (week 4).
const LJ = side('LJ', 'Lost Judgement', ['Sanford#9669245', 'Chunchunmuru32#2470357', 'Oracle#8776056', 'hankjwimbleton#5275131'])
const SNT = side('SNT', 'Saints', ['Oki#9429682', 'Nemo#8410521', 'Wilt#7705263', 'face#2321639', 'slkyJ#1111111'])
const sentry: Board = {
  mode: 'HARDPOINT',
  map: 'SENTRY',
  teams: [
    team('LOST JUDGEMENT', 89, [['Oracle', 18, 23], ['Chunchunmuru32', 9, 24], ['Sanford', 14, 30], ['hank j wimbledon', 13, 30]]),
    team('TEAM ZVAS', 250, [['face', 40, 13], ['Økï', 24, 16], ['Nemo', 7, 19], ['sanity', 34, 7]]),
  ],
}

describe('nameScore', () => {
  it('reads stylized names, clan tags and numbers as the plain name', () => {
    expect(nameScore('Økï', 'Oki#9429682')).toBe(100)
    expect(nameScore('ÜŁTRÎX', 'Ultrix#1234567')).toBe(100)
    expect(nameScore('[GB]Xander', 'Xander#1234567')).toBe(100)
    expect(nameScore('Ghost Face', 'GhostFace#5012437')).toBe(100)
    expect(nameScore('sanity', 'Wilt#7705263')).toBe(0)
    expect(nameScore('Oracle', 'Ac#3305299')).toBe(0)
  })
})

describe('fillFromBoard', () => {
  it('puts each team on its side whatever order the board has them in', () => {
    for (const [home, away] of [[LJ, SNT], [SNT, LJ]] as const) {
      const f = fillFromBoard(sentry, home, away)
      const snt = home === SNT ? f.home : f.away
      const lj = home === SNT ? f.away : f.home
      expect(snt.map((l) => l.key)).toEqual(['face#2321639', 'Oki#9429682', 'Nemo#8410521', ''])
      expect(snt[3]).toEqual({ key: '', name: '', kills: 34, deaths: 7 })
      expect(lj.map((l) => l.kills)).toEqual([18, 9, 14, 13])
      expect(f.scores).toEqual(home === SNT ? { home: 250, away: 89 } : { home: 89, away: 250 })
      expect(f.warnings).toEqual([])
    }
  })
  it('asks about names that are unknown or only close', () => {
    expect(fillFromBoard(sentry, LJ, SNT).items).toEqual([
      { side: 'home', index: 3, board: 'hank j wimbledon', kind: 'check' },
      { side: 'away', index: 3, board: 'sanity', kind: 'pick' },
    ])
  })
  it('uses a name the caster already matched, but an exact name wins', () => {
    const wilt = { key: 'Wilt#7705263', name: 'Wilt#7705263' }
    const f = fillFromBoard(sentry, LJ, SNT, { [aliasKey('sanity')]: wilt, [aliasKey('Nemo')]: wilt })
    expect(f.away.map((l) => l.key)).toEqual(['face#2321639', 'Oki#9429682', 'Nemo#8410521', 'Wilt#7705263'])
    expect(f.items.map((i) => i.board)).toEqual(['hank j wimbledon'])
  })
  it('never uses a player twice, and the exact name gets them', () => {
    const b: Board = { mode: null, map: null, teams: [team('A', 1, [['Ghost Face', 1, 2], ['face', 3, 4]]), team('B', 2, [['Oracle', 5, 6]])] }
    const f = fillFromBoard(b, SNT, LJ)
    expect(f.home.map((l) => l.key)).toEqual(['', 'face#2321639', '', ''])
    expect(f.warnings).toEqual(['Only 2 of 4 players found for SNT.', 'Only 1 of 4 players found for LJ.'])
  })
  it('asks when two players have the same name', () => {
    const b: Board = { mode: null, map: null, teams: [team('LJ', 1, [['Oracle', 1, 2]]), team('SNT', 2, [['face', 5, 6]])] }
    const f = fillFromBoard(b, side('LJ', 'Lost Judgement', ['Oracle#1234567', 'Oracle#7654321']), SNT)
    expect(f.items).toEqual([{ side: 'home', index: 0, board: 'Oracle', kind: 'check' }])
  })
  it('says when it can’t tell the teams apart, and leaves unread numbers empty', () => {
    const b: Board = { mode: null, map: null, teams: [team('ALPHA', 1, [['アキレス', 22, null]]), team('BRAVO', 2, [['zzz', 1, 1]])] }
    const f = fillFromBoard(b, SNT, LJ)
    expect(f.home[0]).toEqual({ key: '', name: '', kills: 22, deaths: null })
    expect(f.warnings[0]).toContain('Couldn’t tell which team')
    expect(f.warnings.some((w) => w.includes('every death for SNT'))).toBe(true)
    expect(aliasKey('アキレス')).not.toBe('')
  })
})

describe('checks against the result', () => {
  const maps = [
    { number: 1, mode: 'Hardpoint', map: 'Sentry', homeScore: 89, awayScore: 250 },
    { number: 2, mode: 'Hijack', map: 'Munition', homeScore: 0, awayScore: 300 },
    { number: 3, mode: 'Search & Destroy', map: 'Silkworm', homeScore: 6, awayScore: 2 },
  ]
  it('spots a screenshot of another map, whichever way round the labels were read', () => {
    expect(wrongMapWarning(sentry, maps[0], maps)).toBeNull()
    expect(wrongMapWarning({ mode: 'MUNITION', map: 'CDL HIJACK', teams: [] }, maps[1], maps)).toBeNull()
    expect(wrongMapWarning({ mode: 'MUNITION', map: 'CDL HIJACK', teams: [] }, maps[0], maps)).toContain('which is Map 2')
    expect(wrongMapWarning({ mode: 'SEARCH AND DESTROY', map: 'SILKWORM', teams: [] }, maps[2], maps)).toBeNull()
    expect(wrongMapWarning({ mode: 'Hardpoint', map: null, teams: [] }, maps[1], maps)).toBeNull()
    expect(wrongMapWarning(sentry, undefined, maps)).toBeNull()
  })
  it('spots a screenshot from before the end', () => {
    const tags = { home: 'JKRZ', away: 'SNT' }
    expect(scoreWarning({ home: 5, away: 2 }, maps[2], tags)).toContain('JKRZ 5–2 SNT')
    expect(scoreWarning({ home: 6, away: 2 }, maps[2], tags)).toBeNull()
    expect(scoreWarning({ home: null, away: 2 }, maps[2], tags)).toBeNull()
  })
})
