/**
 * Team-scheduled match times (rulebook 6). Mirrors match_time_problem() in the database so the
 * form can explain a problem before submitting; the database is the real check.
 */
import { leagueWeekBounds, LEAGUE_TZ } from './time'

const HOUR = 3_600_000
/** Proposals made later than this before the deadline don't count when deciding who forfeits. */
export const PROPOSAL_CUTOFF_MS = 24 * HOUR
/** A team needs this long between its own matches. */
export const TEAM_GAP_MS = 2 * HOUR

export interface TimedMatch {
  id: string
  status: string
  scheduledAt: string
  timeTbd: boolean
  playBy: string | null
  home: { id: string }
  away: { id: string }
}

/** Monday 12:00 AM (league time) of the deadline's week: the earliest a time can be. */
export function weekStart(playBy: string, tz: string = LEAGUE_TZ): Date {
  return leagueWeekBounds(playBy, tz).start
}

/** Why `at` can't be proposed for the match (null when it can). `others` are the season's other matches. */
export function matchTimeProblem(at: Date, m: TimedMatch, others: TimedMatch[] = [], now = Date.now()): string | null {
  if (Number.isNaN(at.getTime())) return 'Choose a date and time.'
  if (!m.playBy) return 'This match has a fixed time.'
  if (m.status !== 'scheduled') return "This match has started or finished, so its time can't change."
  if (!m.timeTbd && new Date(m.scheduledAt).getTime() < now + HOUR) return "The match starts within an hour, so its time can't change now."
  if (at.getTime() < now + HOUR) return 'Pick a time at least 1 hour from now.'
  if (at < weekStart(m.playBy)) return "Pick a time in the match's week (from Monday)."
  if (!m.timeTbd && at.getTime() === new Date(m.scheduledAt).getTime()) return "That's already the match time."
  const teams = [m.home.id, m.away.id]
  const clash = others.find(
    (x) =>
      x.id !== m.id &&
      x.status !== 'cancelled' &&
      !x.timeTbd &&
      (teams.includes(x.home.id) || teams.includes(x.away.id)) &&
      Math.abs(new Date(x.scheduledAt).getTime() - at.getTime()) < TEAM_GAP_MS,
  )
  if (clash) return "That's within 2 hours of another match for one of these teams. Leave at least 2 hours between a team's matches."
  return null
}

/** A time after the deadline is allowed (the deadline is a written rule staff enforce by hand), but worth a warning. */
export function afterDeadline(at: Date, m: Pick<TimedMatch, 'playBy'>): boolean {
  return Boolean(m.playBy) && at.getTime() > new Date(m.playBy!).getTime()
}

/** Whether a team's proposals still count toward the no-show rule (made 24h+ before the deadline). */
export function proposalsStillCount(playBy: string, now = Date.now()): boolean {
  return now <= new Date(playBy).getTime() - PROPOSAL_CUTOFF_MS
}
