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
