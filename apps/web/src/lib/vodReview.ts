import { isVideoLink } from './broadcast'
import { leagueWeekBounds } from './time'

/** A started match nobody has reported yet drops off the review list after this long. */
const PLAYED_AFTER_MS = 4 * 3600_000

export interface ReviewMatch {
  status: string
  /** The start time; while timeTbd it holds the deadline. */
  scheduledAt: string
  timeTbd: boolean
}

/**
 * The matches a team should prepare for: everything still to play up to the end of this league week
 * (Monday to Sunday), or the next week with matches when this one has none left.
 */
export function reviewMatches<T extends ReviewMatch>(matches: T[], now = new Date()): T[] {
  const toPlay = matches
    .filter((m) => m.status === 'scheduled' || m.status === 'checkin_open')
    .filter((m) => m.timeTbd || Date.parse(m.scheduledAt) > now.getTime() - PLAYED_AFTER_MS)
    .sort((a, b) => Date.parse(a.scheduledAt) - Date.parse(b.scheduledAt))
  const first = toPlay[0]
  if (!first) return []
  // An overdue match with no agreed time sits in the past, so the week never starts before today.
  const from = new Date(Math.max(now.getTime(), Date.parse(first.scheduledAt)))
  const { end } = leagueWeekBounds(from.toISOString())
  return toPlay.filter((m) => Date.parse(m.scheduledAt) < end.getTime())
}

/** A match's replay: the link added after the cast, else a stream link that points at one video. */
export function replayUrl(m: { vodUrl: string | null; broadcastUrl: string | null; live: boolean }): string | null {
  if (m.live) return null
  return m.vodUrl ?? (isVideoLink(m.broadcastUrl) ? m.broadcastUrl : null)
}
