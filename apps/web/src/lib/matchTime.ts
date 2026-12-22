/**
 * Team-scheduled match times (rulebook 6). Mirrors match_time_problem() in the database so the
 * form can explain a problem before submitting; the database is the real check.
 *
 * Playoffs (rule 6.8): in rounds 1 and 2 `playBy` is the latest time the teams can agree on (6 PM ET
 * on the playoff day), a hard limit. Those matches keep their default time, the playoff night, unless
 * the two teams agree on another one, so the default is usually later than `playBy`.
 *
 * Season 2 on: `scheduleBy` (Wednesday 5 PM ET) is when the teams have to agree by. It turns on the
 * newer rules: 5 hours' notice, 2 hours between any two league matches, `playBy` is a hard limit, and
 * after `scheduleBy`, or once Staff set the time, only Staff change it.
 */
import { formatLeagueTime, leagueWeekBounds, LEAGUE_TZ } from './time'

const HOUR = 3_600_000
/** Proposals made later than this before the deadline don't count when deciding who forfeits. */
export const PROPOSAL_CUTOFF_MS = 24 * HOUR
/** A team needs this long between its own matches. */
export const TEAM_GAP_MS = 1 * HOUR
/** With scheduleBy: how far ahead a time has to be, and the gap between any two league matches. */
export const NOTICE_MS = 5 * HOUR
export const LEAGUE_GAP_MS = 2 * HOUR

export interface TimedMatch {
  id: string
  status: string
  scheduledAt: string
  timeTbd: boolean
  playBy: string | null
  /** The teams agree on a time by then; null = the older rules. */
  scheduleBy?: string | null
  timeSetByStaff?: boolean
  stage?: string
  home: { id: string; tag?: string }
  away: { id: string; tag?: string }
}

/** The closest match with a set time less than 2 hours from `at` (public.match_overlap). */
export function overlapping<T extends Pick<TimedMatch, 'id' | 'status' | 'scheduledAt' | 'timeTbd'>>(at: number, matchId: string, others: readonly T[]): T | null {
  const gap = (x: T) => Math.abs(Date.parse(x.scheduledAt) - at)
  return (
    others
      .filter((x) => x.id !== matchId && !x.timeTbd && !['cancelled', 'forfeit'].includes(x.status) && gap(x) < LEAGUE_GAP_MS)
      .sort((a, b) => gap(a) - gap(b))[0] ?? null
  )
}

/** Monday 12:00 AM (league time) of the deadline's week: the earliest a time can be. */
export function weekStart(playBy: string, tz: string = LEAGUE_TZ): Date {
  return leagueWeekBounds(playBy, tz).start
}

/** Why `at` can't be proposed for the match (null when it can). `others` are the season's other matches. */
export function matchTimeProblem(at: Date, m: TimedMatch, others: TimedMatch[] = [], now = Date.now()): string | null {
  if (Number.isNaN(at.getTime())) return 'Choose a date and time.'
  if (!m.playBy) return m.stage === 'playoff' ? "The teams can't pick a time for this playoff match: it's played on the playoff night." : 'This match has a fixed time.'
  if (m.status !== 'scheduled') return "This match has started or finished, so its time can't change."
  if (!m.timeTbd && new Date(m.scheduledAt).getTime() < now + HOUR) return "The match starts within an hour, so its time can't change now."
  if (m.scheduleBy) {
    if (m.timeSetByStaff) return "Staff set this match's time, so only Staff can change it."
    if (now >= Date.parse(m.scheduleBy)) return 'The time to agree has passed. Only Staff can set or move it now.'
    if (at.getTime() < now + NOTICE_MS) return 'Pick a time at least 5 hours from now.'
    if (at.getTime() > Date.parse(m.playBy)) return `The match has to start by ${formatLeagueTime(m.playBy)}. Pick an earlier time.`
  }
  if (at.getTime() < now + HOUR) return 'Pick a time at least 1 hour from now.'
  if (at < weekStart(m.playBy)) return "Pick a time in the match's week (from Monday)."
  if (!m.timeTbd && at.getTime() === new Date(m.scheduledAt).getTime()) return "That's already the match time."
  if (m.stage === 'playoff' && at.getTime() > new Date(m.playBy).getTime()) return `The latest start teams can agree on in the playoffs is ${formatLeagueTime(m.playBy)}. Pick an earlier time.`
  if (m.scheduleBy) {
    const x = overlapping(at.getTime(), m.id, others)
    if (!x) return null
    const name = x.home.tag && x.away.tag ? `${x.home.tag} vs ${x.away.tag} (${formatLeagueTime(x.scheduledAt)})` : 'another match'
    return `That's too close to ${name}. League matches start at least 2 hours apart, in both divisions.`
  }
  const teams = [m.home.id, m.away.id]
  const clash = others.find(
    (x) =>
      x.id !== m.id &&
      x.status !== 'cancelled' &&
      !x.timeTbd &&
      (teams.includes(x.home.id) || teams.includes(x.away.id)) &&
      Math.abs(new Date(x.scheduledAt).getTime() - at.getTime()) < TEAM_GAP_MS,
  )
  if (clash) return "That's within 1 hour of another match for one of these teams. Leave at least 1 hour between a team's matches."
  return null
}

/** Whether the teams can still agree on a (new) time: not started, and in the playoffs not too late for the limit. */
export function canPickTime(m: Pick<TimedMatch, 'status' | 'scheduledAt' | 'timeTbd' | 'playBy' | 'stage' | 'scheduleBy' | 'timeSetByStaff'>, now = Date.now()): boolean {
  if (m.status !== 'scheduled' || !m.playBy) return false
  if (!m.timeTbd && Date.parse(m.scheduledAt) <= now + HOUR) return false
  if (m.scheduleBy) return !m.timeSetByStaff && Date.parse(m.scheduleBy) > now && Date.parse(m.playBy) >= now + NOTICE_MS
  return m.stage !== 'playoff' || Date.parse(m.playBy) >= now + HOUR
}

/** A time after the deadline is allowed (the deadline is a written rule staff enforce by hand), but worth a warning. */
export function afterDeadline(at: Date, m: Pick<TimedMatch, 'playBy'>): boolean {
  return Boolean(m.playBy) && at.getTime() > new Date(m.playBy!).getTime()
}

/** Whether a team's proposals still count toward the no-show rule (made 24h+ before the deadline). */
export function proposalsStillCount(playBy: string, now = Date.now()): boolean {
  return now <= new Date(playBy).getTime() - PROPOSAL_CUTOFF_MS
}
