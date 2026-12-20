/**
 * Availability poll: which hours the two teams can play a match with no agreed time. Mirrors what
 * public.availability_state() returns; the counting and the best times are worked out there.
 * A helper only: it never sets a time and never counts as proposing one.
 */
import { playerName } from '@/lib/players'

export interface PollSlot {
  /** League (Eastern) day, YYYY-MM-DD. */
  day: string
  at: string
  home: number
  away: number
}
export interface PollPerson {
  id: string
  teamId: string
  name: string
  answered: boolean
  slots: string[]
}
export interface Poll {
  open: boolean
  slots: PollSlot[]
  /** Up to 3 start times 4 or more from each team can make, best first. */
  best: PollSlot[]
  players: { home: number; away: number }
  answered: { home: number; away: number }
  people: PollPerson[]
}

const iso = (at: string) => new Date(at).toISOString()

export interface PollRow {
  open: boolean
  slots: PollSlot[]
  best: string[]
  players: { home: number; away: number }
  answered: { home: number; away: number }
  people: { id: string; team_id: string; discord_username: string | null; activision_id: string | null; answered: boolean; slots: string[] }[]
}

export function toPoll(r: PollRow): Poll {
  const slots = r.slots.map((s) => ({ ...s, at: iso(s.at) }))
  return {
    open: r.open,
    slots,
    best: r.best.flatMap((b) => slots.find((s) => s.at === iso(b)) ?? []),
    players: r.players,
    answered: r.answered,
    people: r.people.map((p) => ({
      id: p.id,
      teamId: p.team_id,
      name: playerName({ discordUsername: p.discord_username, activisionId: p.activision_id }),
      answered: p.answered,
      slots: p.slots.map(iso),
    })),
  }
}

/** The poll as it looks once `userId` (on the `side` team) has picked `mine`, before the server answers. */
export function withAnswer(poll: Poll, userId: string, side: 'home' | 'away', mine: string[]): Poll {
  const before = poll.people.find((p) => p.id === userId)
  if (!before) return poll
  const shift = (s: PollSlot): PollSlot => ({ ...s, [side]: s[side] + Number(mine.includes(s.at)) - Number(before.slots.includes(s.at)) })
  return {
    ...poll,
    slots: poll.slots.map(shift),
    best: poll.best.map(shift).filter((s) => s.home >= 4 && s.away >= 4),
    answered: { ...poll.answered, [side]: poll.answered[side] + Number(!before.answered) },
    people: poll.people.map((p) => (p.id === userId ? { ...p, answered: true, slots: mine } : p)),
  }
}

export const toggleSlot = (mine: string[], at: string): string[] => (mine.includes(at) ? mine.filter((x) => x !== at) : [...mine, at].sort())

export const pollDays = (poll: Pick<Poll, 'slots'>): string[] => [...new Set(poll.slots.map((s) => s.day))]
