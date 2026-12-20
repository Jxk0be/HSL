import type { MemberRole } from '@/lib/teams'

/** Last season's team the viewer may bring back (my_returning_team(), migration bring_back_team). */
export interface ReturningTeam {
  id: string
  name: string
  tag: string
  description: string | null
  logo_url: string | null
  banner_url: string | null
  from_season: string
  captain: string | null
  /** Set while the co-captain still has to wait for last season's captain. */
  wait_until: string | null
  was_manager: boolean
  players: ReturningPlayer[]
}

export interface ReturningPlayer {
  id: string
  name: string
  avatar_url: string | null
  role: MemberRole
  is_captain: boolean
  is_co_captain: boolean
  /** Why they can't be invited, or null. */
  problem: string | null
  /** They can be invited, but have to finish their profile before they can accept. */
  needs_profile: boolean
}

export interface BringBackResult {
  team_id: string
  invited: number
  failed: { name: string; message: string }[]
}

/** Everyone who can be invited starts ticked. */
export const defaultPicks = (t: ReturningTeam): string[] => t.players.filter((p) => !p.problem).map((p) => p.id)

/** "Saints is back. 4 invites sent." */
export function bringBackMessage(name: string, r: BringBackResult): string {
  const invites = r.invited === 0 ? 'Invite your players from this page.' : r.invited === 1 ? '1 invite sent.' : `${r.invited} invites sent.`
  return `${name} is back. ${invites} Staff approve teams once they have 4 players.`
}

/** One line per player whose invite was refused, or null. */
export function failedInvites(r: BringBackResult): string | null {
  return r.failed.length ? `Not invited: ${r.failed.map((f) => `${f.name} (${f.message.replace(/\.$/, '')})`).join(', ')}.` : null
}
