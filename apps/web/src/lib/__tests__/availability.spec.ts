import { describe, expect, it } from 'vitest'
import { pollDays, toggleSlot, toPoll, withAnswer, type PollRow } from '../availability'

const at = (h: number) => `2027-01-12T0${h}:00:00.000Z`
const row: PollRow = {
  open: true,
  // Postgres writes +00:00, not Z.
  slots: [1, 2, 3].map((h) => ({ day: h === 3 ? '2027-01-12' : '2027-01-11', at: `2027-01-12T0${h}:00:00+00:00`, home: h === 1 ? 4 : 0, away: h === 1 ? 4 : 0 })),
  best: ['2027-01-12T01:00:00+00:00'],
  players: { home: 5, away: 5 },
  answered: { home: 4, away: 4 },
  people: [
    { id: 'me', team_id: 'h', discord_username: 'me', activision_id: 'Me#1234567', answered: true, slots: ['2027-01-12T01:00:00+00:00'] },
    { id: 'new', team_id: 'a', discord_username: null, activision_id: 'New#1234567', answered: false, slots: [] },
  ],
}

describe('availability poll', () => {
  it('reads the database answer with comparable times', () => {
    const p = toPoll(row)
    expect(p.best).toEqual([{ day: '2027-01-11', at: at(1), home: 4, away: 4 }])
    expect(p.people[0]).toMatchObject({ name: 'me', slots: [at(1)] })
    expect(pollDays(p)).toEqual(['2027-01-11', '2027-01-12'])
  })

  it('shows your answer at once', () => {
    const p = withAnswer(toPoll(row), 'me', 'home', [at(2)])
    expect(p.slots.map((s) => s.home)).toEqual([3, 1, 0])
    expect(p.best).toEqual([]) // only 3 of ours left at that time
    expect(p.answered).toEqual({ home: 4, away: 4 })
    const q = withAnswer(toPoll(row), 'new', 'away', [])
    expect(q.answered.away).toBe(5)
  })

  it('toggles an hour', () => {
    expect(toggleSlot([at(2)], at(1))).toEqual([at(1), at(2)])
    expect(toggleSlot([at(1), at(2)], at(1))).toEqual([at(2)])
  })
})
