import type { Database } from '@/types/database'

/**
 * Staff role labels. The database keeps staff_roles values owner / admin / caster; HSL shows them as:
 *   owner  → Admin  (everything; several allowed)
 *   admin  → Staff  (everything except seasons, season settings, divisions, user roles and Discord settings)
 *   integrity → Integrity Director (the Player Integrity tab: reviews flagged players)
 *   caster → Caster (the casting desk / caster section)
 * Mirrors public.role_label() in the database (used by the audit feed). Use these for every label.
 */
export type StaffRole = Database['public']['Enums']['staff_role']

const LABELS: Record<StaffRole, string> = { owner: 'Admin', admin: 'Staff', integrity: 'Integrity Director', caster: 'Caster' }

/** Highest first: the order roles are listed in. */
export const STAFF_ROLE_ORDER: readonly StaffRole[] = ['owner', 'admin', 'integrity', 'caster']

/** Display label for a stored role. Audit feed values 'system' (the bot) and unknown values get readable fallbacks. */
export function roleLabel(role: string | null | undefined): string {
  if (!role) return 'Staff'
  if (role === 'system') return 'HSL bot'
  return (LABELS as Record<string, string>)[role] ?? role.charAt(0).toUpperCase() + role.slice(1)
}

/** One-line description of what each role can do (Admin → User roles). */
export const ROLE_HELP: Record<StaffRole, string> = {
  owner: 'Everything: seasons, season settings, divisions, schedules, the playoff bracket, Health, user roles and Discord settings, plus all Staff work.',
  admin: 'Settles mismatches and disputes, approves teams, rosters and rank exceptions, edits content, sets match times and forfeits. Not schedules, the playoff bracket or Health.',
  integrity: 'Player Integrity: reviews players flagged as far above or below their division, then clears or restricts them. Give Staff too for the rest of the Control center.',
  caster: 'Claims matches to cast, goes live with a stream link and adds replays.',
}

/** Roles sorted highest first (for badges). */
export function sortRoles<T extends string>(roles: readonly T[]): T[] {
  const rank = (r: string) => {
    const i = (STAFF_ROLE_ORDER as readonly string[]).indexOf(r)
    return i === -1 ? STAFF_ROLE_ORDER.length : i
  }
  return [...roles].sort((a, b) => rank(a) - rank(b))
}

/** The label for someone's highest role, or null if they have none. */
export function topRoleLabel(roles: readonly string[]): string | null {
  const top = sortRoles(roles)[0]
  return top ? roleLabel(top) : null
}
