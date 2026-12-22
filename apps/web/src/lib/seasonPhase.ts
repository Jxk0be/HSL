/**
 * Where a season is (signups, preseason, week N, playoffs, complete) and what's next. Pure, so the
 * dashboard, the season hub and the matches page agree. League dates follow the season time zone.
 */
import { defaultPlayoffNight } from './bracket'
import { LEAGUE_TZ, NIGHTS, addDays, mondayOf, toZoned, zonedToUtc } from './time'

export type SeasonStatus = 'draft' | 'signups' | 'regular' | 'playoffs' | 'complete'

export interface PhaseSeason {
  status: SeasonStatus | string
  starts_on: string | null
  regular_weeks: number
  timezone?: string | null
  roster_lock_at?: string | null
  match_nights?: readonly string[] | null
  match_time?: string | null
  /** Teams set their own times each week (rule 6): the week's milestone is its deadline. */
  team_scheduling?: boolean | null
  /** Weekly deadline on Sunday, "19:00:00". */
  play_by_time?: string | null
  /** 5 = Season 2's match week: the teams agree on their times by Wednesday 5 PM. */
  regular_best_of?: number
  playoff_teams?: number | null
  /** Playoff night, set on Control center → Season → Playoffs. Empty = the default night. */
  playoffs_start_at?: string | null
}

export interface SeasonStep {
  key: string
  label: string
}

/** Key for week N of the regular season. */
export const weekKey = (n: number) => `week-${n}`

/** The steps shown in season progress bars. Preseason appears only when the season has one. */
export function seasonSteps(season: Pick<PhaseSeason, 'regular_weeks'>, hasPreseason = false): SeasonStep[] {
  const weeks = Array.from({ length: Math.max(0, season.regular_weeks) }, (_, i) => ({
    key: weekKey(i + 1),
    label: `Week ${i + 1}`,
  }))
  return [
    { key: 'signups', label: 'Signups' },
    ...(hasPreseason ? [{ key: 'preseason', label: 'Preseason' }] : []),
    ...weeks,
    { key: 'playoffs', label: 'Playoffs' },
    { key: 'complete', label: 'Completed' },
  ]
}

/** Monday (YYYY-MM-DD) of week 1: the Monday of the week holding starts_on. */
export function weekOneMonday(season: Pick<PhaseSeason, 'starts_on'>): string | null {
  return season.starts_on ? mondayOf(season.starts_on) : null
}

/**
 * When the playoffs start: the night saved on Control center → Season → Playoffs, else the default
 * one (the Saturday after the regular season, 8:30 PM league time). Null without a start date.
 */
export function playoffsStart(
  season: Pick<PhaseSeason, 'starts_on' | 'regular_weeks' | 'timezone' | 'playoffs_start_at'>,
): Date | null {
  if (season.playoffs_start_at) return new Date(season.playoffs_start_at)
  const monday = weekOneMonday(season)
  if (!monday) return null
  const night = defaultPlayoffNight(addDays(monday, season.regular_weeks * 7), addDays)
  return zonedToUtc(night.date, night.start, season.timezone ?? LEAGUE_TZ)
}

/** Short league dates for the season's steps: "Nov 16–22" per week, "Dec 19" for the playoffs. */
export function stepDates(
  season: Pick<PhaseSeason, 'starts_on' | 'regular_weeks' | 'timezone' | 'playoffs_start_at'>,
): Record<string, string> {
  const monday = weekOneMonday(season)
  const playoffs = playoffsStart(season)
  const day = (date: string, month = true) =>
    new Date(`${date}T00:00:00Z`).toLocaleDateString('en-US', { timeZone: 'UTC', day: 'numeric', ...(month ? { month: 'short' } : {}) })
  const out: Record<string, string> = {}
  for (let n = 1; monday && n <= season.regular_weeks; n++) {
    const from = addDays(monday, (n - 1) * 7)
    const to = addDays(from, 6)
    out[weekKey(n)] = `${day(from)}–${day(to, from.slice(0, 7) !== to.slice(0, 7))}`
  }
  if (playoffs) out.playoffs = day(toZoned(playoffs.toISOString(), season.timezone ?? LEAGUE_TZ).date)
  return out
}

/** Regular-season week (1-based, unclamped) holding `now`, or null without a start date. */
export function weekAt(season: Pick<PhaseSeason, 'starts_on' | 'timezone'>, now: Date): number | null {
  const monday = weekOneMonday(season)
  if (!monday) return null
  const today = toZoned(now.toISOString(), season.timezone ?? LEAGUE_TZ).date
  const days = Math.round(
    (Date.parse(`${mondayOf(today)}T00:00:00Z`) - Date.parse(`${monday}T00:00:00Z`)) / 86_400_000,
  )
  return Math.floor(days / 7) + 1
}

/** The current step key (one of seasonSteps' keys, or 'draft'). */
export function getSeasonPhase(season: PhaseSeason, now: Date = new Date(), hasPreseason = false): string {
  switch (season.status) {
    case 'draft':
      return 'draft'
    case 'signups':
      return hasPreseason ? 'preseason' : 'signups'
    case 'regular': {
      const w = weekAt(season, now) ?? 1
      // The weeks are over; the season itself only moves on when an Admin ends it.
      if (w > Math.max(season.regular_weeks, 1)) return 'playoffs'
      return weekKey(Math.max(w, 1))
    }
    case 'playoffs':
      return 'playoffs'
    default:
      return 'complete'
  }
}

/** Short human label for a phase key. */
export function phaseLabel(key: string): string {
  if (key.startsWith('week-')) return `Week ${key.slice(5)}`
  return (
    { draft: 'Not started', signups: 'Signups', preseason: 'Preseason', playoffs: 'Playoffs', complete: 'Completed' }[
      key
    ] ?? key
  )
}

export interface Milestone {
  label: string
  at: Date
}

/** Match nights of one league week (Monday `monday`), as instants, in order. */
function nightsOfWeek(season: PhaseSeason, monday: string): Date[] {
  const tz = season.timezone ?? LEAGUE_TZ
  if (season.team_scheduling) return []
  const time = (season.match_time ?? '21:00').slice(0, 5)
  return (season.match_nights ?? ['tue', 'thu'])
    .map((n) => NIGHTS.indexOf(n as (typeof NIGHTS)[number]))
    .filter((i) => i >= 0)
    .sort((a, b) => a - b)
    .map((i) => zonedToUtc(addDays(monday, i), time, tz))
}

/**
 * The next dated thing to count down to: season start, roster lock, the next match night or the
 * start of playoffs. Null when nothing is scheduled.
 */
export function nextMilestone(season: PhaseSeason, now: Date = new Date()): Milestone | null {
  const tz = season.timezone ?? LEAGUE_TZ
  const monday = weekOneMonday(season)
  const candidates: Milestone[] = []

  if (monday && (season.status === 'signups' || season.status === 'draft')) {
    const first = season.team_scheduling ? zonedToUtc(monday, '00:00', tz) : nightsOfWeek(season, monday)[0]
    if (first) candidates.push({ label: 'Season starts', at: first })
  }
  if (season.roster_lock_at && season.status !== 'complete') {
    candidates.push({ label: 'Roster lock', at: new Date(season.roster_lock_at) })
  }
  if (monday && season.status === 'regular') {
    const w = weekAt(season, now) ?? 1
    for (const week of [w, w + 1]) {
      if (week < 1 || week > season.regular_weeks) continue
      const weekMonday = addDays(monday, (week - 1) * 7)
      if (season.team_scheduling) {
        // Team-scheduled: every match that week has to start by Sunday's deadline.
        if (season.regular_best_of === 5) candidates.push({ label: `Week ${week} · agree on match times by`, at: zonedToUtc(addDays(weekMonday, 2), '17:00', tz) })
        const time = (season.play_by_time ?? '19:00').slice(0, 5)
        candidates.push({ label: `Week ${week} · matches must start by`, at: zonedToUtc(addDays(weekMonday, 6), time, tz) })
        continue
      }
      nightsOfWeek(season, weekMonday).forEach((at, i) =>
        candidates.push({ label: `Week ${week} · match night ${i + 1}`, at }),
      )
    }
  }
  const playoffs = playoffsStart(season)
  if (playoffs && (season.status === 'regular' || season.status === 'playoffs')) {
    candidates.push({ label: 'Playoffs', at: playoffs })
  }
  return candidates.filter((c) => c.at.getTime() > now.getTime()).sort((a, b) => a.at.getTime() - b.at.getTime())[0] ?? null
}
