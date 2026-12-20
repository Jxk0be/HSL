/** Pure helpers for Season 1 account claims (imported players). Tested in __tests__/importedClaims.spec.ts. */

export type ClaimStatus = 'pending' | 'approved' | 'denied' | 'cancelled'

export const CLAIM_STATUS_LABELS: Record<ClaimStatus, string> = {
  pending: 'Waiting for staff',
  approved: 'Approved',
  denied: 'Denied',
  cancelled: 'Canceled',
}

export interface MyClaim {
  id: string
  status: ClaimStatus
  note: string | null
  reviewNote: string | null
  reviewedAt: string | null
  createdAt: string
  name: string
  activisionId: string | null
  team: { name: string; tag: string } | null
}

export interface MyClaimState {
  /** The imported player this account is already linked to. */
  linked: { name: string; team: { name: string; tag: string } | null } | null
  /** Newest first. */
  claims: MyClaim[]
  /** The imported season has ended: a claim moves stats only, and onboarding doesn't ask. */
  seasonOver?: boolean
}

export interface ClaimablePlayer {
  id: string
  name: string
  activisionId: string | null
  team: { id: string; name: string; tag: string; logoUrl: string | null } | null
  role: 'starter' | 'sub' | null
  isCaptain: boolean
}

/** The claim to show: a pending one, else the latest reviewed one (a cancel shows nothing). */
export function currentClaim(state: MyClaimState): MyClaim | null {
  const pending = state.claims.find((c) => c.status === 'pending')
  if (pending) return pending
  const latest = state.claims[0]
  return latest && latest.status !== 'cancelled' ? latest : null
}

/** Onboarding asks by itself only while the imported season runs; My Profile keeps offering it. */
export const asksAtSignup = (state: MyClaimState, isPlayer: boolean) => !state.seasonOver && canClaim(state, isPlayer)

/** Ask "Already on one of the official teams for Season 1?" only to players with no link and nothing pending. */
export function canClaim(state: MyClaimState, isPlayer: boolean): boolean {
  return isPlayer && !state.linked && !state.claims.some((c) => c.status === 'pending')
}

/** Rows grouped by team (teams A–Z, teamless last), keeping the server order inside each group. */
export function groupByTeam(rows: ClaimablePlayer[]): { key: string; label: string; players: ClaimablePlayer[] }[] {
  const groups = new Map<string, { key: string; label: string; players: ClaimablePlayer[] }>()
  for (const r of rows) {
    const key = r.team?.id ?? ''
    if (!groups.has(key)) groups.set(key, { key, label: r.team ? `${r.team.name} [${r.team.tag}]` : 'No team', players: [] })
    groups.get(key)!.players.push(r)
  }
  return [...groups.values()].sort((a, b) => (a.key === '') !== (b.key === '') ? (a.key === '' ? 1 : -1) : a.label.localeCompare(b.label))
}

/** "Starter", "Sub · Captain", … for a picker row. */
export function rosterLabel(p: Pick<ClaimablePlayer, 'role' | 'isCaptain'>): string {
  const parts = [p.role === 'starter' ? 'Starter' : p.role === 'sub' ? 'Sub' : null, p.isCaptain ? 'Captain' : null]
  return parts.filter(Boolean).join(' · ')
}

/** Staff view: how the two Activision IDs compare (ignoring case and the #number). */
export function activisionCompare(account: string | null, imported: string | null): 'same' | 'name' | 'different' | 'unknown' {
  if (!account || !imported) return 'unknown'
  if (account.toLowerCase() === imported.toLowerCase()) return 'same'
  const base = (s: string) => s.split('#')[0]!.trim().toLowerCase()
  return base(account) === base(imported) ? 'name' : 'different'
}

export const ACTIVISION_COMPARE_LABELS: Record<ReturnType<typeof activisionCompare>, string> = {
  same: 'Activision IDs match',
  name: 'Same name, different number',
  different: 'Activision IDs differ',
  unknown: 'Can’t compare: an Activision ID is missing',
}
