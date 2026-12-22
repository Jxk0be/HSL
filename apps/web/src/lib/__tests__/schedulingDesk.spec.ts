import { describe, expect, it } from 'vitest'
import {
  currentDeskWeek,
  deskActions,
  deskBlock,
  deskWarnings,
  openSlots,
  deskStatus,
  doubleForfeitBlock,
  forfeitConsequences,
  forfeitsAfter,
  matchesSearch,
  outcomeLabel,
  pastDeadline,
  timeAgo,
  type DeskRow,
} from '../schedulingDesk'

const team = (id: string, name: string, forfeits = 0) => ({ id, name, tag: name.slice(0, 3).toUpperCase(), logoUrl: null, forfeits, tried: false })

const row = (over: Partial<DeskRow> = {}): DeskRow => ({
  id: 'm',
  divisionId: null,
  divisionName: null,
  stage: 'regular',
  playoffRound: null,
  week: 2,
  status: 'scheduled',
  timeTbd: true,
  scheduledAt: '2027-01-10T19:00:00Z',
  playBy: '2027-01-10T19:00:00Z',
  doubleForfeit: false,
  forfeitTeamId: null,
  winnerTeamId: null,
  homeSeries: null,
  awaySeries: null,
  home: team('h', 'Saints'),
  away: team('a', 'Wolves', 1),
  proposalCount: 0,
  pending: null,
  outcome: 'double',
  reschedule: null,
  channelId: null,
  recused: false,
  ...over,
})

describe('deskStatus', () => {
  it('covers every state', () => {
    expect(deskStatus(row())).toBe('needs_time')
    expect(deskStatus(row({ pending: { id: 'p', teamId: 'h', proposedAt: 'x', createdAt: 'x', by: null } }))).toBe('proposed')
    expect(deskStatus(row({ timeTbd: false }))).toBe('agreed')
    expect(deskStatus(row({ timeTbd: false, playBy: null }))).toBe('fixed')
    expect(deskStatus(row({ timeTbd: false, playBy: null, reschedule: { id: 'r', teamId: 'h', proposedAt: 'x', status: 'pending', createdAt: 'x', respondedAt: null } }))).toBe('reschedule')
    expect(deskStatus(row({ status: 'forfeit' }))).toBe('settled')
  })
  it("reads a playoff quarterfinal at the night's start as fixed, until the teams agree on another time", () => {
    const qf = { stage: 'playoff' as const, timeTbd: false, scheduledAt: '2026-12-20T01:30:00Z', defaultAt: '2026-12-20T01:30:00Z', playBy: '2026-12-20T03:00:00Z' }
    expect(deskStatus(row(qf))).toBe('fixed')
    expect(deskStatus(row({ ...qf, pending: { id: 'p', teamId: 'h', proposedAt: 'x', createdAt: 'x', by: null } }))).toBe('proposed')
    expect(deskStatus(row({ ...qf, scheduledAt: '2026-12-18T01:30:00Z' }))).toBe('agreed')
  })
  it('flags a missed deadline', () => {
    expect(pastDeadline(row(), new Date('2027-01-11T00:00:00Z').getTime())).toBe(true)
    expect(pastDeadline(row(), new Date('2027-01-09T00:00:00Z').getTime())).toBe(false)
    expect(pastDeadline(row({ timeTbd: false }), new Date('2027-01-11T00:00:00Z').getTime())).toBe(false)
  })
})

describe('outcomeLabel', () => {
  it('names the team', () => {
    expect(outcomeLabel(row({ outcome: 'away_forfeits' }))).toMatch(/^Wolves forfeits/)
    expect(outcomeLabel(row({ outcome: 'seed' }))).toBe('Higher seed advances: Saints')
    expect(outcomeLabel(row({ outcome: 'double' }))).toMatch(/both teams lose 0–2/)
    expect(outcomeLabel(row({ outcome: null }))).toBeNull()
  })
})

describe('forfeits', () => {
  it('counts a new single and double forfeit', () => {
    expect(forfeitsAfter(row(), 'away', 'away')).toBe(2)
    expect(forfeitsAfter(row(), 'away', 'home')).toBe(0)
    expect(forfeitsAfter(row(), 'both', 'home')).toBe(1)
  })
  it('gives an overturned forfeit back first', () => {
    // Wolves' 1 forfeit is this match; now Saints forfeit instead.
    const r = row({ status: 'forfeit', forfeitTeamId: 'a', winnerTeamId: 'h' })
    expect(forfeitsAfter(r, 'home', 'away')).toBe(0)
    expect(forfeitsAfter(r, 'home', 'home')).toBe(1)
    expect(forfeitsAfter(r, 'away', 'away')).toBe(1)
  })
  it('explains the consequences in plain words', () => {
    expect(forfeitConsequences(row(), 'away')).toEqual([
      'Wolves loses 0–2; Saints wins 2–0.',
      'Forfeits this season for Wolves: 1 → 2, which reaches the removal limit (rule 12.2).',
    ])
    expect(forfeitConsequences(row({ status: 'confirmed', timeTbd: false }), 'both')[1]).toBe('This replaces the current result.')
  })
  it('scores a grand final (best of 5) forfeit 3–0', () => {
    expect(forfeitConsequences(row({ stage: 'playoff', bestOf: 5 }), 'home')[0]).toBe('Saints loses 0–3; Wolves wins 3–0.')
  })
  it('refuses double forfeits outside the regular season', () => {
    expect(doubleForfeitBlock(row())).toBeNull()
    expect(doubleForfeitBlock(row({ stage: 'playoff' }))).toMatch(/needs a winner/)
  })
})

describe('helpers', () => {
  it('picks the first week with open matches', () => {
    expect(currentDeskWeek([row({ week: 1, status: 'confirmed' }), row({ week: 2 }), row({ week: 3 })])).toBe(2)
    expect(currentDeskWeek([row({ week: 1, status: 'confirmed' })])).toBe(1)
    expect(currentDeskWeek([])).toBeNull()
  })
  it('searches both teams by name or tag', () => {
    expect(matchesSearch(row(), 'wol')).toBe(true)
    expect(matchesSearch(row(), 'SAI')).toBe(true)
    expect(matchesSearch(row(), 'xyz')).toBe(false)
  })
})

describe('timeAgo and actions', () => {
  it('formats relative times', () => {
    const now = new Date('2027-01-10T12:00:00Z').getTime()
    expect(timeAgo('2027-01-10T11:59:30Z', now)).toBe('just now')
    expect(timeAgo('2027-01-10T09:00:00Z', now)).toBe('3h ago')
    expect(timeAgo('2027-01-07T12:00:00Z', now)).toBe('3d ago')
  })
  it('offers the right actions', () => {
    expect(deskActions(row())).toEqual({ setTime: true, extend: true, forfeit: true })
    expect(deskActions(row({ timeTbd: false }))).toEqual({ setTime: true, extend: false, forfeit: true })
    expect(deskActions(row({ status: 'confirmed', timeTbd: false }))).toEqual({ setTime: false, extend: false, forfeit: true })
    expect(deskActions(row({ recused: true }))).toEqual({ setTime: false, extend: false, forfeit: false })
  })
})

describe('Season 2: agree by Wednesday, 2 hours apart', () => {
  // Week of Mon Jan 4 2027 (ET): agree by Wed 5 PM, start by Sun 7 PM.
  const NOW = Date.parse('2027-01-06T22:00:00Z')
  const s2 = row({ id: 'm1', scheduleBy: '2027-01-06T22:00:00Z', playBy: '2027-01-11T00:00:00Z', scheduledAt: '2027-01-11T00:00:00Z', bestOf: 5 })
  const set = (id: string, at: string, home = 'x', away = 'y') => row({ id, timeTbd: false, scheduledAt: at, home: team(home, home.toUpperCase()), away: team(away, away.toUpperCase()) })
  const at = Date.parse('2027-01-09T01:00:00Z') // Fri 8 PM ET

  it('counts as late once the teams ran out of time to agree', () => {
    expect(pastDeadline(s2, NOW)).toBe(true)
    expect(pastDeadline(s2, NOW - 1000)).toBe(false)
  })
  it('warns about overlaps in either division, short notice and times outside the week', () => {
    expect(deskWarnings(s2, [s2, set('m2', '2027-01-09T03:00:00Z')], at, NOW)).toEqual([])
    expect(deskWarnings(s2, [s2, set('m2', '2027-01-09T02:00:00Z')], at, NOW)[0]).toMatch(/2 hours from X vs Y/)
    expect(deskWarnings(s2, [], NOW + 4 * 3_600_000, NOW)).toEqual(['Less than 5 hours from now.'])
    expect(deskWarnings(s2, [], Date.parse('2027-01-11T01:00:00Z'), NOW)[0]).toMatch(/last start time/)
    expect(deskWarnings(row(), [set('m2', '2027-01-09T02:00:00Z')], at, NOW)).toEqual([])
  })
  it("never lets one team's own matches overlap", () => {
    expect(deskBlock(s2, [set('m2', '2027-01-09T02:00:00Z', 'h')], at)).toMatch(/already plays/)
    expect(deskBlock(s2, [set('m2', '2027-01-09T02:00:00Z')], at)).toBeNull()
  })
  it('lists the free slots of the week in Eastern time', () => {
    const slots = openSlots(s2, [s2, set('m2', '2027-01-09T00:00:00Z')], NOW) // Fri 7 PM ET is taken
    const day = (d: string) => slots.find((x) => x.day === d)?.slots.map((x) => x.toISOString()) ?? []
    expect(slots[0]!.day).toBe('2027-01-06')
    expect(day('2027-01-06')).toEqual(['2027-01-07T03:00:00.000Z']) // 10 PM: exactly 5 hours away
    expect(day('2027-01-08')).toEqual(['2027-01-09T03:00:00.000Z']) // 6 and 8 PM overlap
    expect(day('2027-01-09')).toHaveLength(6)
    expect(day('2027-01-10')).toHaveLength(4)
  })
})
