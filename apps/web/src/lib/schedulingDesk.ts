/**
 * Admin → Scheduling (scheduling_desk()): pure helpers for the desk's status filters, the
 * predicted deadline outcome and the forfeit drawer's consequence summary. Tested in
 * __tests__/schedulingDesk.spec.ts.
 */
import { winsNeeded } from './reporting'

export interface DeskTeam {
  id: string
  name: string
  tag: string
  logoUrl: string | null
  /** Forfeits this season (teams.forfeit_count; 2 = removal under rule 12.2). */
  forfeits: number
  /** Proposed a time at least 24 hours before the deadline. */
  tried: boolean
}

export interface DeskProposal {
  id: string
  teamId: string
  proposedAt: string
  createdAt: string
  by: string | null
}

export interface DeskReschedule {
  id: string
  teamId: string | null
  proposedAt: string
  status: 'pending' | 'accepted' | 'declined' | 'expired' | 'cancelled'
  createdAt: string
  respondedAt: string | null
}

export type DeskOutcome = 'away_forfeits' | 'home_forfeits' | 'double' | 'seed'

export interface DeskRow {
  id: string
  divisionId: string | null
  divisionName: string | null
  stage: 'regular' | 'playoff' | 'preseason'
  playoffRound: number | null
  /** matches.best_of: 3, or 5 for the playoff final. Missing = 3. */
  bestOf?: number
  week: number
  status: string
  timeTbd: boolean
  scheduledAt: string
  defaultAt?: string
  playBy: string | null
  doubleForfeit: boolean
  forfeitTeamId: string | null
  winnerTeamId: string | null
  homeSeries: number | null
  awaySeries: number | null
  home: DeskTeam
  away: DeskTeam
  proposalCount: number
  pending: DeskProposal | null
  outcome: DeskOutcome | null
  reschedule: DeskReschedule | null
  channelId: string | null
  recused: boolean
}

export type DeskStatus = 'needs_time' | 'proposed' | 'agreed' | 'fixed' | 'reschedule' | 'settled'

export const DESK_STATUS_LABELS: Record<DeskStatus, string> = {
  needs_time: 'Needs a time',
  proposed: 'Proposed',
  agreed: 'Agreed',
  fixed: 'Fixed time',
  reschedule: 'Reschedule pending',
  settled: 'Settled',
}

const SETTLED = ['confirmed', 'forfeit', 'cancelled']
export const isSettled = (r: Pick<DeskRow, 'status'>) => SETTLED.includes(r.status)

/** Nobody agreed on this time: a fixed-time match, or a playoff quarterfinal still at the night's start (rule 6.8). */
export const onDefaultTime = (r: Pick<DeskRow, 'playBy' | 'stage' | 'scheduledAt' | 'defaultAt'>) =>
  !r.playBy || (r.stage === 'playoff' && r.scheduledAt === r.defaultAt)

/** One status per match, for the badge and the filter. */
export function deskStatus(r: DeskRow): DeskStatus {
  if (isSettled(r)) return 'settled'
  if (r.reschedule?.status === 'pending') return 'reschedule'
  if (r.timeTbd) return r.pending ? 'proposed' : 'needs_time'
  if (onDefaultTime(r)) return r.pending ? 'proposed' : 'fixed'
  return 'agreed'
}

/** True when a team-scheduled match has no agreed time and its deadline has passed. Nothing settles it automatically: staff decide. */
export const pastDeadline = (r: DeskRow, now: number = Date.now()) =>
  r.timeTbd && !isSettled(r) && Boolean(r.playBy) && new Date(r.playBy!).getTime() <= now

/** What rule 6.6 says happens with no agreed time ("Away forfeits" etc.). Staff apply it by hand, if at all. */
export function outcomeLabel(r: Pick<DeskRow, 'outcome' | 'home' | 'away'>): string | null {
  switch (r.outcome) {
    case 'away_forfeits':
      return `${r.away.name} forfeits (never proposed a time in time)`
    case 'home_forfeits':
      return `${r.home.name} forfeits (never proposed a time in time)`
    case 'double':
      return 'Double forfeit: both teams lose 0–2'
    case 'seed':
      return `Higher seed advances: ${r.home.name}`
    default:
      return null
  }
}

export type ForfeitSide = 'home' | 'away' | 'both'

/** Whether this match currently counts as a forfeit against a team (so an overturn gives it back first). */
function countsAgainst(r: DeskRow, teamId: string): boolean {
  if (r.status !== 'forfeit' || r.stage === 'preseason') return false
  return r.doubleForfeit || r.forfeitTeamId === teamId
}

/** A team's forfeit count after this decision. */
export function forfeitsAfter(r: DeskRow, side: ForfeitSide, team: 'home' | 'away'): number {
  const t = r[team]
  const loses = side === 'both' || side === team
  const now = t.forfeits - (countsAgainst(r, t.id) ? 1 : 0)
  return Math.max(now, 0) + (loses && r.stage !== 'preseason' ? 1 : 0)
}

/** Can a double forfeit be recorded here (regular season only)? Null = yes, else the reason. */
export function doubleForfeitBlock(r: Pick<DeskRow, 'stage'>): string | null {
  if (r.stage === 'regular') return null
  return r.stage === 'playoff'
    ? 'A playoff match needs a winner, so both teams can’t forfeit. Pick the team that forfeits.'
    : 'Double forfeits are for the regular season only.'
}

/** Plain-language lines for the forfeit drawer. */
export function forfeitConsequences(r: DeskRow, side: ForfeitSide): string[] {
  const lines: string[] = []
  // A forfeit is a clean sweep: 2–0 in a best-of-3, 3–0 in the best-of-5 final.
  const wins = winsNeeded(r.bestOf ?? 3)
  const score = `0–${wins}`
  if (side === 'both') {
    lines.push(`Both teams lose ${score}. Nobody gets the win.`)
  } else {
    const loser = r[side]
    const winner = side === 'home' ? r.away : r.home
    lines.push(`${loser.name} loses ${score}; ${winner.name} wins ${wins}–0.`)
  }
  if (isSettled(r) && r.status !== 'cancelled') lines.push('This replaces the current result.')
  for (const team of ['home', 'away'] as const) {
    const before = r[team].forfeits
    const after = forfeitsAfter(r, side, team)
    if (before === after) continue
    const limit = after >= 2 && before < 2 ? ', which reaches the removal limit (rule 12.2)' : ''
    lines.push(`Forfeits this season for ${r[team].name}: ${before} → ${after}${limit}.`)
  }
  if (r.stage === 'preseason') lines.push('Preseason forfeits don’t count toward the limit.')
  return lines
}

/** The current league week of the season's matches: the first week with an unsettled match, else the last week. */
export function currentDeskWeek(rows: readonly DeskRow[]): number | null {
  if (!rows.length) return null
  const open = rows.filter((r) => !isSettled(r)).map((r) => r.week)
  return open.length ? Math.min(...open) : Math.max(...rows.map((r) => r.week))
}

/** Free-text team search (name or tag, either side). */
export function matchesSearch(r: Pick<DeskRow, 'home' | 'away'>, q: string): boolean {
  const s = q.trim().toLowerCase()
  if (!s) return true
  return [r.home.name, r.home.tag, r.away.name, r.away.tag].some((x) => x.toLowerCase().includes(s))
}

/** "3h ago", "2d ago", "just now". */
export function timeAgo(iso: string, now: number = Date.now()): string {
  const s = Math.max(0, Math.round((now - new Date(iso).getTime()) / 1000))
  if (s < 60) return 'just now'
  const m = Math.floor(s / 60)
  if (m < 60) return `${m}m ago`
  const h = Math.floor(m / 60)
  if (h < 48) return `${h}h ago`
  return `${Math.floor(h / 24)}d ago`
}

/** Which actions the desk offers for a match (the database re-checks each one). */
export function deskActions(r: DeskRow): { setTime: boolean; extend: boolean; forfeit: boolean } {
  const open = ['scheduled', 'checkin_open', 'awaiting_reports'].includes(r.status)
  return {
    setTime: !r.recused && open,
    extend: !r.recused && r.status === 'scheduled' && r.timeTbd && Boolean(r.playBy),
    forfeit: !r.recused && r.status !== 'cancelled',
  }
}
