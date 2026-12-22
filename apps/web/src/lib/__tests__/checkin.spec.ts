import { describe, expect, it } from 'vitest'
import { emptySheetMap, type Sheet } from '@/lib/casterStats'
import { needsMyCheckin, toCheckinState, uncheckedOnSheet } from '@/lib/checkin'
import { nextMatchAction } from '@/composables/useDashboard'
import type { MatchCardData } from '@/composables/useMatches'

const NOW = Date.parse('2027-01-08T12:00:00Z')
const at = (h: number) => new Date(NOW + h * 3600_000).toISOString()
const match = (over: object = {}) => ({ id: 'm', status: 'scheduled', scheduledAt: at(30), timeTbd: false, scheduleBy: at(-20), broadcastLive: false, ...over })

describe('player check-in', () => {
  it('asks from the moment there is a time until the start, once', () => {
    expect(needsMyCheckin(match(), new Set(), NOW)).toBe(true)
    expect(needsMyCheckin(match(), new Set(['m']), NOW)).toBe(false)
    expect(needsMyCheckin(match({ timeTbd: true }), new Set(), NOW)).toBe(false)
    expect(needsMyCheckin(match({ scheduledAt: at(0) }), new Set(), NOW)).toBe(false)
    expect(needsMyCheckin(match({ scheduleBy: null }), new Set(), NOW)).toBe(false)
  })

  it('sends any player to check in, and never a captain to the old check-in', () => {
    const m = (over: object = {}) => match(over) as unknown as MatchCardData
    expect(nextMatchAction(m(), false, NOW, true)).toBe('checkin')
    expect(nextMatchAction(m({ scheduledAt: at(0.1) }), true, NOW, false)).toBe('view')
    expect(nextMatchAction(m({ scheduledAt: at(-0.1) }), true, NOW, false)).toBe('report')
    expect(nextMatchAction(m({ scheduledAt: at(0.1), scheduleBy: null }), true, NOW)).toBe('checkin')
  })

  it('names players on the sheet who were not checked in for that team', () => {
    const line = (key: string, name: string) => ({ key, name, kills: 1, deaths: 1 })
    const map = (n: number, home: ReturnType<typeof line>[], away: ReturnType<typeof line>[]) => ({ ...emptySheetMap(n), home, away })
    const sheet = { notes: '', maps: [map(1, [line('1', 'Rook'), line('2', 'Vandal')], [line('3', 'Mako'), line('new:x', 'Walk In')]), map(2, [line('2', 'Vandal')], [])] } as Sheet
    const state = toCheckinState({ open: false, people: [], may_play: [{ id: 'u1', team_id: 'h' }, { id: 'u3', team_id: 'h' }] })
    const roster = [{ key: '1', userId: 'u1' }, { key: '2', userId: 'u2' }, { key: '3', userId: 'u3' }]
    expect(uncheckedOnSheet(sheet, { home: { id: 'h', tag: 'ALP' }, away: { id: 'a', tag: 'BRV' } }, roster, state.mayPlay)).toEqual([
      'Vandal [ALP] wasn’t checked in (map 1, 2).',
      'Mako [BRV] wasn’t checked in (map 1).',
      'Walk In [BRV] wasn’t checked in (map 1).',
    ])
  })
})
