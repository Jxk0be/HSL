/**
 * Plain-English result lines for staff lists and the score editor (pure; tested in
 * __tests__/matchOutcomeText.spec.ts). A forfeit counts as the winner taking every map it needed
 * (2–0 in a best-of-3, 3–0 in a best-of-5); a double forfeit is a loss for both.
 */
export type MatchStatus = 'scheduled' | 'checkin_open' | 'live' | 'awaiting_reports' | 'disputed' | 'confirmed' | 'forfeit' | 'cancelled'

export interface OutcomeInput {
  status: MatchStatus
  homeId: string
  awayId: string
  home: string
  away: string
  homeSeries: number | null
  awaySeries: number | null
  forfeitTeamId: string | null
  doubleForfeit: boolean
  bestOf: number
  timeTbd: boolean
}

const STATUS_LABELS: Record<MatchStatus, string> = {
  scheduled: 'Scheduled',
  checkin_open: 'Check-in',
  live: 'Live',
  awaiting_reports: 'Awaiting reports',
  disputed: 'Disputed',
  confirmed: 'Final',
  forfeit: 'Forfeit',
  cancelled: 'Canceled',
}
export const statusLabel = (s: MatchStatus): string => STATUS_LABELS[s]

const winsNeeded = (bestOf: number) => Math.floor(bestOf / 2) + 1

/** One line: who won and how, or where the match stands. */
export function outcomeLine(m: OutcomeInput): string {
  const need = winsNeeded(m.bestOf)
  switch (m.status) {
    case 'cancelled':
      return 'Canceled: not played and not counted'
    case 'forfeit': {
      if (m.doubleForfeit || !m.forfeitTeamId) return `Double forfeit: both teams take a 0–${need} loss`
      const [loser, winner] = m.forfeitTeamId === m.homeId ? [m.home, m.away] : [m.away, m.home]
      return `${loser} forfeited, so ${winner} wins ${need}–0`
    }
    case 'confirmed':
    case 'disputed': {
      const h = m.homeSeries
      const a = m.awaySeries
      if (h === null || a === null || h === a) return m.status === 'disputed' ? 'Disputed: no agreed score yet' : 'Final'
      const line = h > a ? `${m.home} won ${h}–${a}` : `${m.away} won ${a}–${h}`
      return m.status === 'disputed' ? `Disputed (reported: ${line})` : line
    }
    case 'awaiting_reports':
      return 'Played: waiting for the captains to report'
    default:
      return m.timeTbd ? 'Not played yet: no time agreed' : 'Not played yet'
  }
}
