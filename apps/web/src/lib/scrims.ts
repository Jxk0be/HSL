/**
 * Scrims: practice matches between league teams. Mirrors scrim_post_as() in the database so the form
 * can explain a problem before sending it; the database is the real check. Nothing here counts.
 */
export interface ScrimTeam {
  id: string
  name: string
  tag: string
  logo_url: string | null
  /** Only with 2+ divisions. */
  division_id: string | null
  division: string | null
}

export interface Scrim {
  id: string
  status: 'open' | 'set'
  starts_at: string
  best_of: number
  note: string | null
  team: ScrimTeam
  opponent: ScrimTeam | null
  /** Why the viewer's team can't accept it. Only for people who set up their team's scrims. */
  problem: string | null
  /** The two teams' private Discord channel. Only for those teams. */
  channel_id: string | null
}

/** public.scrim_board(). */
export interface ScrimBoard {
  /** The viewer's approved team this season. */
  team_id: string | null
  /** Captain, co-captain or manager: can post, accept and call off. */
  can_manage: boolean
  scrims: Scrim[]
}

export const FORMATS = [1, 3, 5, 7] as const
export const NOTE_MAX = 200
export const MAX_OPEN = 3
const MIN = 60_000
const HOUR = 60 * MIN
export const NOTICE_MS = 15 * MIN
export const AHEAD_MS = 14 * 24 * HOUR
/** Between any two of a team's scrims or league matches. */
const GAP_MS = 2 * HOUR
/** Between two of a team's open posts. */
const POST_GAP_MS = 1 * HOUR

const at = (s: Pick<Scrim, 'starts_at'>) => Date.parse(s.starts_at)
export const isMine = (s: Scrim, teamId: string | null) => Boolean(teamId) && (s.team.id === teamId || s.opponent?.id === teamId)

/** The page's three lists. Open posts leave when they start, even before the next reload. */
export function splitScrims(board: ScrimBoard, division: string, now: number) {
  const live = board.scrims.filter((s) => s.status === 'set' || at(s) > now)
  const others = live.filter((s) => !isMine(s, board.team_id) && (!division || s.team.division_id === division || s.opponent?.division_id === division))
  return {
    mine: live.filter((s) => isMine(s, board.team_id)),
    open: others.filter((s) => s.status === 'open'),
    set: others.filter((s) => s.status === 'set'),
  }
}

/** The divisions of everyone listed, for the filter. Empty with fewer than 2. */
export function scrimDivisions(board: ScrimBoard): { value: string; label: string }[] {
  const found = new Map<string, string>()
  for (const s of board.scrims) for (const t of [s.team, s.opponent]) if (t?.division_id && t.division) found.set(t.division_id, t.division)
  return found.size < 2 ? [] : [...found].map(([value, label]) => ({ value, label })).sort((a, b) => a.label.localeCompare(b.label))
}

/** Why the team can't post any scrim right now, or null. */
export function postingBlocked(mine: readonly Scrim[]): string | null {
  return mine.filter((s) => s.status === 'open').length >= MAX_OPEN ? `Your team has ${MAX_OPEN} open posts. Take one down to post another.` : null
}

/** Why a scrim can't be posted for `when`, or null. League matches are checked by the database. */
export function postProblem(when: Date | null, mine: readonly Scrim[], now: number): string | null {
  if (!when) return 'Pick a day and a start time.'
  const t = when.getTime()
  if (t < now + NOTICE_MS) return 'Pick a time at least 15 minutes from now.'
  if (t > now + AHEAD_MS) return 'Scrims can be posted up to 14 days ahead.'
  const gap = (s: Scrim) => Math.abs(at(s) - t)
  if (mine.some((s) => s.status === 'set' && gap(s) < GAP_MS)) return 'Your team has a scrim within 2 hours of that time.'
  if (mine.some((s) => s.status === 'open' && gap(s) < POST_GAP_MS)) return 'Your team already has a post for about that time.'
  return null
}
