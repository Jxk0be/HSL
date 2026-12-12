/** Pure helpers for Control center → Imported players. */

export type ImportedStatus = 'waiting' | 'linked' | 'flagged' | 'added'

export const IMPORTED_STATUS_LABELS: Record<ImportedStatus, string> = {
  waiting: 'Waiting to sign in',
  linked: 'Linked',
  flagged: 'Flagged',
  added: 'Added by name',
}

interface Row {
  name: string
  activisionId: string | null
  userId: string | null
  userName: string | null
  note: string | null
  team: { name: string; tag: string } | null
  /** Typed in by name on a stat sheet. */
  addedByName?: boolean
  playedTag?: string | null
}

/** Flagged = has a note (possible duplicate, a name to check, or a roster problem on claim). */
export function importedMatches(row: Row, status: ImportedStatus | '', search: string): boolean {
  if (status === 'waiting' && row.userId) return false
  if (status === 'linked' && !row.userId) return false
  if (status === 'flagged' && !row.note) return false
  if (status === 'added' && !row.addedByName) return false
  const q = search.trim().toLowerCase()
  if (!q) return true
  return [row.name, row.activisionId, row.userName, row.team?.name, row.team?.tag, row.playedTag].some((s) => s?.toLowerCase().includes(q))
}

/** "11 maps · 260–209 · 1.24 K/D", or "No stats". */
export function importedStatLine(maps: number, kills: number, deaths: number): string {
  if (!maps) return 'No stats'
  const kd = (kills / Math.max(deaths, 1)).toFixed(2)
  return `${maps} ${maps === 1 ? 'map' : 'maps'} · ${kills}–${deaths} · ${kd} K/D`
}

/** What linking does, in one sentence, for the confirm step. */
export function linkConsequence(row: { name: string; role: 'starter' | 'sub' | null; isCaptain: boolean; team: { name: string; status: string; hasCaptain: boolean } | null }, account: string): string {
  const parts = [`${account} gets the stats of ${row.name}.`]
  if (row.team && row.team.status === 'approved' && row.role) {
    parts.push(`They join ${row.team.name} as a ${row.role === 'starter' ? 'starter' : 'sub'}.`)
    if (row.isCaptain && !row.team.hasCaptain) parts.push(`They become captain of ${row.team.name}.`)
  }
  return parts.join(' ')
}
