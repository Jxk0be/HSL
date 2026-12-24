import { describe, expect, it } from 'vitest'
import {
  allModes,
  bracketRounds,
  bracketStarted,
  finishedScores,
  formatKind,
  formatLines,
  formatText,
  mergeSeeds,
  moveItem,
  nextMatchOf,
  parseScore,
  phaseOf,
  rankText,
  resizeFormat,
  roundName,
  scoreOptions,
  shuffled,
  sizeText,
  splitEntries,
  splitTournaments,
  type TournamentEntry,
  type TournamentMatch,
} from '../tournaments'

const match = (m: Partial<TournamentMatch>): TournamentMatch => ({
  id: 'm', round: 1, slot: 1, modes: ['Hijack', 'Hijack', 'Hijack'], best_of: 3, status: 'ready', home_entry_id: 'a', away_entry_id: 'b', home_score: null, away_score: null,
  winner_entry_id: null, forfeit: false, home_reported: false, away_reported: false, home_report: null, away_report: null, ...m,
})
const entry = (id: string, ready_at: string | null): TournamentEntry => ({ id, name: id, tag: id, logo_url: null, captain_id: null, seed: null, ready_at, players: [] })
const rules = { team_size: 4, max_subs: 2, max_teams: 8, min_rank: null, max_rank: null }

describe('tournament formats', () => {
  const rotation = ['HP', 'S&D', 'Hijack']
  it('lists each part of the bracket, joining neighbors that play the same', () => {
    const labels = (a: string[], b: string[], c: string[], max_teams = 8) => formatLines({ modes: a, semifinal_modes: b, final_modes: c, max_teams }).map((l) => l.label)
    expect(labels(['HP'], ['HP'], ['HP'])).toEqual(['Every round'])
    expect(labels(['HP'], ['S&D'], ['S&D'], 4)).toEqual(['Every round'])
    expect(labels(['HP'], ['HP'], ['S&D'])).toEqual(['Early rounds and semifinals', 'Final'])
    expect(labels(['HP'], ['S&D'], ['S&D'])).toEqual(['Early rounds', 'Semifinals and final'])
    expect(labels(['HP'], ['S&D'], ['HP'])).toEqual(['Early rounds', 'Semifinals', 'Final'])
  })
  it('knows one mode, all modes and map by map', () => {
    expect(allModes(rotation, 5)).toEqual(['HP', 'S&D', 'Hijack', 'HP', 'S&D'])
    expect(formatKind(['S&D', 'S&D', 'S&D'], rotation)).toEqual({ kind: 'one', mode: 'S&D' })
    expect(formatKind(['HP', 'S&D', 'Hijack'], rotation)).toEqual({ kind: 'all' })
    expect(formatKind(['HP', 'HP', 'S&D'], rotation)).toEqual({ kind: 'custom' })
  })
  it('keeps the kind of format when the series gets longer or shorter', () => {
    expect(resizeFormat(['S&D'], 3, rotation)).toEqual(['S&D', 'S&D', 'S&D'])
    expect(resizeFormat(allModes(rotation, 3), 5, rotation)).toEqual(allModes(rotation, 5))
    expect(resizeFormat(['HP', 'HP', 'S&D'], 5, rotation)).toEqual(['HP', 'HP', 'S&D', 'HP', 'S&D'])
    expect(resizeFormat(allModes(rotation, 5), 1, rotation)).toEqual(['HP'])
  })
})

describe('tournaments', () => {
  it('closes registration at the deadline, only while it is open', () => {
    const t = { status: 'open' as const, registration_closes_at: '2027-01-01T00:00:00Z' }
    const at = new Date(t.registration_closes_at).getTime()
    expect(phaseOf(t, at - 1)).toBe('open')
    expect(phaseOf(t, at)).toBe('closed')
    expect(phaseOf({ ...t, status: 'live' }, at)).toBe('live')
  })

  it('puts the format in words', () => {
    expect(sizeText(rules)).toBe('4v4 · up to 2 subs')
    expect(sizeText({ ...rules, team_size: 2, max_subs: 0 })).toBe('2v2')
    expect(rankText(rules)).toBe('Any rank')
    expect(rankText({ min_rank: 'gold', max_rank: 'crimson_1' })).toBe('Gold to Crimson 1')
    expect(rankText({ min_rank: null, max_rank: 'diamond' })).toBe('Diamond and below')
    expect(formatText(['Hijack'])).toBe('Best of 1 Hijack')
    expect(formatText(['S&D', 'S&D', 'S&D'])).toBe('Best of 3 S&D')
    expect(formatText(['HP', 'S&D', 'HP'])).toBe('Best of 3: HP, S&D, HP')
  })

  it('lists what is coming soonest first and what is over newest first', () => {
    const t = (id: string, status: 'open' | 'complete', starts_at: string) => ({ id, status, starts_at })
    const { current, past } = splitTournaments([t('b', 'open', '2027-02-01'), t('a', 'open', '2027-01-01'), t('c', 'complete', '2026-01-01'), t('d', 'complete', '2026-02-01')])
    expect([...current, ...past].map((x) => x.id)).toEqual(['a', 'b', 'd', 'c'])
  })

  it('gives spots in the order teams became ready', () => {
    const s = splitEntries([entry('x', null), entry('late', '2027-01-03'), entry('first', '2027-01-01'), entry('second', '2027-01-02')], 2)
    expect(s.inside.map((e) => e.id)).toEqual(['first', 'second'])
    expect(s.waitlist.map((e) => e.id)).toEqual(['late'])
    expect(s.short.map((e) => e.id)).toEqual(['x'])
  })

  it('names rounds from the final back', () => {
    expect([1, 2, 3, 4, 5].map((r) => roundName(r, 5))).toEqual(['Round 1', 'Round 2', 'Quarterfinals', 'Semifinals', 'Final'])
    expect(bracketRounds([match({ round: 2 }), match({ id: 's2', slot: 2 }), match({ id: 's1' })]).map((r) => r.matches.map((m) => m.id))).toEqual([['s1', 's2'], ['m']])
    expect(bracketRounds([])).toEqual([])
  })

  it('offers only finished scores', () => {
    expect(finishedScores(3)).toEqual([[2, 0], [2, 1], [1, 2], [0, 2]])
    expect(finishedScores(1)).toEqual([[1, 0], [0, 1]])
    expect(scoreOptions(match({}), 'Alpha', 'Bravo')[2]).toEqual({ value: '1-2', label: 'Bravo won 2–1' })
    expect(parseScore('1-2')).toEqual([1, 2])
    expect(parseScore('clear')).toBeNull()
  })

  it('finds the match a team plays next and when the bracket is fixed', () => {
    const list = [match({ id: '1', status: 'done' }), match({ id: '2', status: 'waiting' }), match({ id: '3', home_entry_id: 'c', away_entry_id: 'a' })]
    expect(nextMatchOf(list, 'a')?.id).toBe('3')
    expect(nextMatchOf(list, null)).toBeNull()
    expect(bracketStarted([match({}), match({ status: 'bye' })])).toBe(false)
    expect(bracketStarted([match({ away_reported: true })])).toBe(true)
  })

  it('reorders seeds', () => {
    expect(moveItem(['a', 'b', 'c'], 2, -1)).toEqual(['a', 'c', 'b'])
    expect(moveItem(['a', 'b'], 0, -1)).toEqual(['a', 'b'])
    expect(mergeSeeds(['c', 'gone', 'a'], ['a', 'b', 'c'])).toEqual(['c', 'a', 'b'])
    expect(shuffled(['a', 'b', 'c'], () => 0)).toEqual(['b', 'c', 'a'])
  })
})
