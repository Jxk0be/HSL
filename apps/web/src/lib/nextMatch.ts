import type { MatchCardData } from '@/composables/useMatches'
import { hasPlayerCheckin } from '@/lib/checkin'

const CHECKIN_OPEN_MS = 15 * 60_000
const CHECKIN_CLOSE_MS = 30 * 60_000

export type NextMatchAction = 'schedule' | 'checkin' | 'report' | 'watch' | 'view'

/** What the signed-in player should do next on their own next match. */
export function nextMatchAction(m: MatchCardData, isCaptain: boolean, now = Date.now(), needsMe = false): NextMatchAction {
  // Team-scheduled with no agreed time: scheduledAt is only the deadline.
  if (m.timeTbd) return isCaptain && m.status === 'scheduled' ? 'schedule' : 'view'
  const start = new Date(m.scheduledAt).getTime()
  if (m.broadcastLive) return 'watch'
  if (needsMe) return 'checkin'
  if (isCaptain && !hasPlayerCheckin(m) && now >= start - CHECKIN_OPEN_MS && now <= start + CHECKIN_CLOSE_MS && m.status !== 'disputed') {
    return 'checkin'
  }
  if (isCaptain && now >= start && m.status !== 'disputed') return 'report'
  return 'view'
}
