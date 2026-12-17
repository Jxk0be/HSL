/** Transactions (public.team_transactions_feed): roster moves on approved teams, as /transactions shows them. */

export type TransactionKind = 'approved' | 'joined' | 'manager' | 'left' | 'released' | 'captain' | 'departed'

export interface Transaction {
  id: number
  kind: TransactionKind
  createdAt: string
  seasonId: string
  seasonName: string
  team: { id: string; name: string; tag: string; logoUrl: string | null }
  player: { id: string; name: string; avatarUrl: string | null } | null
  prevPlayer: { id: string; name: string } | null
  role: string | null
  byStaff: boolean
}

export type TransactionFilter = 'all' | 'joins' | 'drops' | 'captains' | 'approvals'

export const TRANSACTION_FILTERS: readonly { value: TransactionFilter; label: string }[] = [
  { value: 'all', label: 'All' },
  { value: 'joins', label: 'Signings' },
  { value: 'drops', label: 'Departures' },
  { value: 'captains', label: 'Captains' },
  { value: 'approvals', label: 'Approvals' },
]

const FILTER_KINDS: Record<Exclude<TransactionFilter, 'all'>, readonly TransactionKind[]> = {
  joins: ['joined', 'manager'],
  drops: ['left', 'released', 'departed'],
  captains: ['captain'],
  approvals: ['approved'],
}

export function matchesFilter(t: Transaction, f: TransactionFilter): boolean {
  return f === 'all' || FILTER_KINDS[f].includes(t.kind)
}

/** A sentence in parts, so the page can link the player and the team. */
export type Segment = { kind: 'text'; text: string } | { kind: 'player'; text: string; id: string } | { kind: 'team'; text: string; id: string }

const KNOWN_PLAYER = 'A player'

export function transactionSentence(t: Transaction): Segment[] {
  const text = (s: string): Segment => ({ kind: 'text', text: s })
  const team: Segment = { kind: 'team', text: t.team.name, id: t.team.id }
  const player: Segment = t.player ? { kind: 'player', text: t.player.name, id: t.player.id } : text(KNOWN_PLAYER)
  switch (t.kind) {
    case 'approved':
      return [team, text(` is approved for ${t.seasonName}.`)]
    case 'joined':
      return [player, text(' joined '), team, text(t.role === 'sub' ? ' as a sub.' : t.role === 'starter' ? ' as a starter.' : '.')]
    case 'manager':
      return [player, text(' is now the manager of '), team, text('.')]
    case 'left':
      return [player, text(' left '), team, text('.')]
    case 'released':
      return t.byStaff ? [text('League Staff took '), player, text(' off '), team, text('.')] : [team, text(' released '), player, text('.')]
    case 'captain': {
      const out: Segment[] = [player, text(' is the new captain of '), team]
      if (t.prevPlayer) out.push(text(' (was '), { kind: 'player', text: t.prevPlayer.name, id: t.prevPlayer.id }, text(').'))
      else out.push(text('.'))
      return out
    }
    case 'departed':
      return [player, text(' is no longer on '), team, text('.')]
  }
}

/** Short label shown as a badge. */
export function transactionLabel(t: Transaction): string {
  switch (t.kind) {
    case 'approved':
      return 'Approved'
    case 'joined':
      return 'Signed'
    case 'manager':
      return 'Manager'
    case 'left':
      return 'Left'
    case 'released':
      return 'Released'
    case 'captain':
      return 'Captain'
    case 'departed':
      return 'Off roster'
  }
}

/** Whether the move adds to a roster (bone badge) or takes from it (faint badge). */
export function isArrival(t: Transaction): boolean {
  return t.kind === 'joined' || t.kind === 'manager' || t.kind === 'approved' || t.kind === 'captain'
}

/** Consecutive rows grouped by the viewer's calendar day, newest first (rows come newest first). */
export function groupByDay(rows: readonly Transaction[], timeZone?: string): { key: string; label: string; rows: Transaction[] }[] {
  const keyFmt = new Intl.DateTimeFormat('en-CA', { timeZone, year: 'numeric', month: '2-digit', day: '2-digit' })
  const labelFmt = new Intl.DateTimeFormat('en-US', { timeZone, weekday: 'long', month: 'short', day: 'numeric', year: 'numeric' })
  const out: { key: string; label: string; rows: Transaction[] }[] = []
  for (const r of rows) {
    const d = new Date(r.createdAt)
    const key = keyFmt.format(d)
    const last = out[out.length - 1]
    if (last && last.key === key) last.rows.push(r)
    else out.push({ key, label: labelFmt.format(d), rows: [r] })
  }
  return out
}

export interface FeedRow {
  id: number
  kind: string
  created_at: string
  season_id: string
  season_name: string
  team_id: string
  team_name: string
  team_tag: string
  team_logo_url: string | null
  user_id: string | null
  user_name: string | null
  user_avatar_url: string | null
  prev_user_id: string | null
  prev_user_name: string | null
  role: string | null
  by_staff: boolean
}

export function toTransaction(r: FeedRow): Transaction {
  return {
    id: r.id,
    kind: r.kind as TransactionKind,
    createdAt: r.created_at,
    seasonId: r.season_id,
    seasonName: r.season_name,
    team: { id: r.team_id, name: r.team_name, tag: r.team_tag, logoUrl: r.team_logo_url },
    player: r.user_id ? { id: r.user_id, name: r.user_name ?? KNOWN_PLAYER, avatarUrl: r.user_avatar_url } : null,
    prevPlayer: r.prev_user_id ? { id: r.prev_user_id, name: r.prev_user_name ?? KNOWN_PLAYER } : null,
    role: r.role,
    byStaff: r.by_staff,
  }
}
