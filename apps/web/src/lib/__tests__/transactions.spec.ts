import { describe, expect, it } from 'vitest'
import { groupByDay, matchesFilter, toTransaction, transactionSentence, type Transaction } from '../transactions'

const base: Parameters<typeof toTransaction>[0] = {
  id: 1,
  kind: 'joined',
  created_at: '2026-12-10T18:00:00Z',
  season_id: 's',
  season_name: 'Season 1',
  team_id: 't',
  team_name: 'Saints',
  team_tag: 'SNT',
  team_logo_url: null,
  user_id: 'u',
  user_name: 'Ace#1',
  user_avatar_url: null,
  prev_user_id: null,
  prev_user_name: null,
  role: 'starter',
  by_staff: false,
}
const tx = (o: Partial<typeof base>): Transaction => toTransaction({ ...base, ...o })
const plain = (t: Transaction) => transactionSentence(t).map((s) => s.text).join('')

describe('transactionSentence', () => {
  it('writes each kind', () => {
    expect(plain(tx({}))).toBe('Ace#1 joined Saints as a starter.')
    expect(plain(tx({ role: 'sub' }))).toBe('Ace#1 joined Saints as a sub.')
    expect(plain(tx({ kind: 'left' }))).toBe('Ace#1 left Saints.')
    expect(plain(tx({ kind: 'released' }))).toBe('Saints released Ace#1.')
    expect(plain(tx({ kind: 'released', by_staff: true }))).toBe('League Staff took Ace#1 off Saints.')
    expect(plain(tx({ kind: 'manager' }))).toBe('Ace#1 is now the manager of Saints.')
    expect(plain(tx({ kind: 'approved' }))).toBe('Saints is approved for Season 1.')
    expect(plain(tx({ kind: 'departed' }))).toBe('Ace#1 is no longer on Saints.')
  })
  it('names the old captain and links both players', () => {
    const t = tx({ kind: 'captain', prev_user_id: 'p', prev_user_name: 'Old#2' })
    expect(plain(t)).toBe('Ace#1 is the new captain of Saints (was Old#2).')
    expect(transactionSentence(t).filter((s) => s.kind === 'player').map((s) => (s as { id: string }).id)).toEqual(['u', 'p'])
  })
  it('handles a deleted account', () => {
    expect(plain(tx({ user_id: null }))).toBe('A player joined Saints as a starter.')
  })
})

describe('filters and days', () => {
  it('filters by group', () => {
    expect(matchesFilter(tx({ kind: 'manager' }), 'joins')).toBe(true)
    expect(matchesFilter(tx({ kind: 'departed' }), 'drops')).toBe(true)
    expect(matchesFilter(tx({ kind: 'joined' }), 'captains')).toBe(false)
    expect(matchesFilter(tx({ kind: 'approved' }), 'all')).toBe(true)
  })
  it('groups consecutive rows by day in the given zone', () => {
    const rows = [tx({ id: 3, created_at: '2026-12-11T03:00:00Z' }), tx({ id: 2, created_at: '2026-12-10T20:00:00Z' }), tx({ id: 1, created_at: '2026-12-09T20:00:00Z' })]
    const ny = groupByDay(rows, 'America/New_York')
    expect(ny.map((d) => d.rows.length)).toEqual([2, 1])
    expect(ny[0]!.label).toBe('Thursday, Dec 10, 2026')
    expect(groupByDay(rows, 'UTC').map((d) => d.rows.length)).toEqual([1, 1, 1])
  })
})
