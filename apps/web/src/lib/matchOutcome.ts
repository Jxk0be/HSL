/** A settled match from one team's side: Win / Loss, with the forfeit noted. Null when not settled or not their match. */
export function teamOutcome(
  m: { status: string; doubleForfeit?: boolean | null; winnerTeamId: string | null; home: { id: string }; away: { id: string } },
  teamId: string | null | undefined,
): { won: boolean; label: string } | null {
  if (!teamId || (m.home.id !== teamId && m.away.id !== teamId)) return null
  if (m.status !== 'confirmed' && m.status !== 'forfeit') return null
  const won = m.winnerTeamId === teamId
  if (m.status === 'confirmed') return { won, label: won ? 'Win' : 'Loss' }
  if (m.doubleForfeit) return { won: false, label: 'Loss · Double forfeit' }
  return { won, label: won ? 'Win · Forfeit' : 'Loss · Forfeit' }
}

/** What a match's status means to a visitor, in a word or two. Null while it's simply scheduled. */
export function statusWord(m: { status: string; doubleForfeit?: boolean | null }): string | null {
  if (m.status === 'forfeit') return m.doubleForfeit ? 'Double forfeit' : 'Forfeit'
  return { confirmed: 'Final', cancelled: 'Canceled', disputed: 'Disputed', awaiting_reports: 'Waiting on reports', checkin_open: 'Check-in open', live: 'In progress' }[m.status] ?? null
}
