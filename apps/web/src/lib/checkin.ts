/**
 * Players checking in for themselves (matches with `scheduleBy`: Season 2's regular season on). Mirrors
 * what public.checkin_state() returns; the rules live in player_check_in_as() and admin_set_checkin().
 * Every other match keeps the captain's check-in (CheckInCard).
 */
import { mapHasStats, type Sheet } from '@/lib/casterStats'
import { playerName } from '@/lib/players'

/** Players a team needs (mirrors team_checked_in). */
export const CHECKIN_NEEDED = 4

export interface CheckinPerson {
  id: string
  teamId: string
  name: string
  emergency: boolean
  checkedIn: boolean
  byStaff: boolean
}
export interface CheckinState {
  /** Players can still check in or take it back (until the match starts). */
  open: boolean
  people: CheckinPerson[]
  /** "team:player" of everyone who may play, also those who left the team since. */
  mayPlay: Set<string>
}
export interface CheckinRow {
  open: boolean
  people: { id: string; team_id: string; discord_username: string | null; activision_id: string | null; emergency: boolean; checked_in: boolean; by_staff: boolean }[]
  may_play: { id: string; team_id: string }[]
}

export const toCheckinState = (r: CheckinRow): CheckinState => ({
  open: r.open,
  people: r.people.map((p) => ({
    id: p.id,
    teamId: p.team_id,
    name: playerName({ discordUsername: p.discord_username, activisionId: p.activision_id }),
    emergency: p.emergency,
    checkedIn: p.checked_in,
    byStaff: p.by_staff,
  })),
  mayPlay: new Set(r.may_play.map((p) => `${p.team_id}:${p.id}`)),
})

export interface CheckinMatch {
  id: string
  status: string
  scheduledAt: string
  timeTbd: boolean
  scheduleBy?: string | null
}
/** Players check in for themselves here, and the match has a time. */
export const hasPlayerCheckin = (m: CheckinMatch) => Boolean(m.scheduleBy && !m.timeTbd)

/** The viewer's own match they can still check in for. `done` = matches they're in for, or marked out of. */
export const needsMyCheckin = (m: CheckinMatch, done: ReadonlySet<string>, now = Date.now()) =>
  hasPlayerCheckin(m) && ['scheduled', 'checkin_open'].includes(m.status) && Date.parse(m.scheduledAt) > now && !done.has(m.id)

/** Players on the stat sheet who weren't checked in, one line each. */
export function uncheckedOnSheet(
  sheet: Sheet,
  teams: { home: { id: string; tag: string }; away: { id: string; tag: string } },
  roster: readonly { key: string; userId: string | null }[],
  mayPlay: ReadonlySet<string>,
): string[] {
  const userOf = new Map(roster.map((o) => [o.key, o.userId]))
  const found = new Map<string, { name: string; tag: string; maps: number[] }>()
  for (const m of sheet.maps.filter(mapHasStats)) {
    for (const side of ['home', 'away'] as const) {
      const team = teams[side]
      for (const line of m[side]) {
        if (!line.key || mayPlay.has(`${team.id}:${userOf.get(line.key) ?? ''}`)) continue
        const id = `${team.id}:${line.key}`
        const seen = found.get(id) ?? { name: line.name, tag: team.tag, maps: [] }
        seen.maps.push(m.number)
        found.set(id, seen)
      }
    }
  }
  return [...found.values()].map((f) => `${f.name} [${f.tag}] wasn’t checked in (map ${f.maps.join(', ')}).`)
}
