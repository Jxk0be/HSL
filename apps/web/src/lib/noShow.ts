/**
 * No-show reports (matches with `scheduleBy`): 15 to 60 minutes after the start, a captain with 4 players
 * checked in can report the other team. The rules live in public.no_show_problem(); this only decides
 * when the card is worth showing.
 */
export const NO_SHOW_FROM = 15 * 60_000
export const NO_SHOW_UNTIL = 60 * 60_000

export interface NoShowState {
  mayReport: boolean
  /** Why the viewer's team can't report; null for everyone who isn't a captain. */
  problem: string | null
  report: { teamId: string; absentTeamId: string; at: string; overturned: { at: string; reason: string } | null; stands: boolean } | null
}
export interface NoShowRow {
  may_report: boolean
  problem: string | null
  report: { team_id: string; absent_team_id: string; at: string; overturned_at: string | null; overturn_reason: string | null; stands: boolean } | null
}
export const toNoShow = (r: NoShowRow): NoShowState => ({
  mayReport: r.may_report,
  problem: r.problem,
  report: r.report && {
    teamId: r.report.team_id,
    absentTeamId: r.report.absent_team_id,
    at: r.report.at,
    overturned: r.report.overturned_at ? { at: r.report.overturned_at, reason: r.report.overturn_reason ?? '' } : null,
    stands: r.report.stands,
  },
})

export interface NoShowMatch {
  id: string
  stage: string
  status: string
  scheduledAt: string
  timeTbd: boolean
  scheduleBy?: string | null
}
export const hasNoShows = (m: NoShowMatch) => Boolean(m.scheduleBy && m.stage === 'regular' && !m.timeTbd)

/** The match has started, has no result, and the hour isn't over: `soon` until 15 minutes in, then `open`. */
export function noShowPhase(m: NoShowMatch, now = Date.now()): 'soon' | 'open' | null {
  if (!hasNoShows(m) || !['scheduled', 'checkin_open', 'live', 'awaiting_reports'].includes(m.status)) return null
  const late = now - Date.parse(m.scheduledAt)
  if (late < 0 || late >= NO_SHOW_UNTIL) return null
  return late < NO_SHOW_FROM ? 'soon' : 'open'
}

/** When the phase changes next, so an open page can follow it. */
export function nextNoShowChange(m: NoShowMatch, now = Date.now()): number | null {
  const start = Date.parse(m.scheduledAt)
  return hasNoShows(m) ? ([start, start + NO_SHOW_FROM, start + NO_SHOW_UNTIL].find((t) => t > now) ?? null) : null
}
