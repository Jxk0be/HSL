import type { Database } from '@/types/database'

export type Platform = Database['public']['Enums']['platform']

export const PLATFORM_OPTIONS: readonly { value: Platform; label: string }[] = [
  { value: 'playstation', label: 'PlayStation' },
  { value: 'xbox', label: 'Xbox' },
  { value: 'pc', label: 'PC' },
]

/** Mirrors the profiles_activision_id_format check constraint: Name#1234567, loosely. */
export const ACTIVISION_ID_PATTERN = /^[^#\s][^#]{1,31}#\d{4,10}$/

export function normalizeActivisionId(raw: string): string {
  return raw.trim().replace(/\s*#\s*/, '#')
}

/** Returns an error message, or null when the ID is valid. */
export function validateActivisionId(raw: string): string | null {
  const id = normalizeActivisionId(raw)
  if (!id) return 'Enter your Activision ID.'
  if (!id.includes('#')) return 'Include the # and the numbers after it, e.g. Name#1234567.'
  if (!ACTIVISION_ID_PATTERN.test(id)) return 'That doesn’t look like an Activision ID (Name#1234567).'
  return null
}

export type CodRank = Database['public']['Enums']['cod_rank']

export const RANK_LABELS: Record<CodRank, string> = {
  bronze: 'Bronze',
  silver: 'Silver',
  gold: 'Gold',
  platinum: 'Platinum',
  diamond: 'Diamond',
  crimson: 'Crimson',
  crimson_1: 'Crimson 1',
  crimson_2: 'Crimson 2',
  crimson_3: 'Crimson 3',
  iridescent: 'Iridescent',
  top250: 'Top 250',
}

/** The three Crimson tiers (Dec 10, 2026). */
export const CRIMSON_TIERS = ['crimson_1', 'crimson_2', 'crimson_3'] as const satisfies readonly CodRank[]

/**
 * Ranks a player can pick, lowest first. The old single 'crimson' isn't one: players who have it
 * keep it until they choose a tier (the database refuses picking it again).
 */
export const RANK_OPTIONS: readonly { value: CodRank; label: string }[] = (
  ['bronze', 'silver', 'gold', 'platinum', 'diamond', ...CRIMSON_TIERS, 'iridescent', 'top250'] as const
).map((value) => ({ value, label: RANK_LABELS[value] }))

export const rankLabel = (r: CodRank | null | undefined) => (r ? RANK_LABELS[r] : 'No rank')

/** Still on the old single Crimson: they need to choose Crimson 1, 2 or 3. */
export const needsCrimsonTier = (r: CodRank | null | undefined) => r === 'crimson'

/**
 * Rules 2.8–2.9: Gold to Crimson play; Iridescent needs an admin-approved exception while the active season
 * requires one (`exceptionRequired`, from iridescent_exception_required(): Season 1 yes, Season 2 on no); Bronze,
 * Silver and Top 250 can't play in the league (8s are open to everyone). The old 'crimson' plays
 * until the active season requires Crimson tiers (`tierRequired`, from crimson_tier_required()).
 * Mirrors rank_block_reason().
 */
export type RankStatus = 'missing' | 'eligible' | 'needs_exception' | 'needs_tier' | 'too_low' | 'too_high'
export function rankStatus(
  rank: CodRank | null | undefined,
  exceptionAt: string | null | undefined,
  tierRequired = false,
  exceptionRequired = true,
): RankStatus {
  switch (rank) {
    case null:
    case undefined:
      return 'missing'
    case 'bronze':
    case 'silver':
      return 'too_low'
    case 'top250':
      return 'too_high'
    case 'iridescent':
      return exceptionAt || !exceptionRequired ? 'eligible' : 'needs_exception'
    case 'crimson':
      return tierRequired ? 'needs_tier' : 'eligible'
    default:
      return 'eligible'
  }
}

export const RANK_STATUS_TEXT: Record<Exclude<RankStatus, 'eligible' | 'missing'>, string> = {
  needs_exception:
    'Iridescent players need an exception approved by an admin before they can join a team (rule 2.9). The admins have been told; you can still play 8s.',
  needs_tier: 'Choose your Crimson tier (Crimson 1, 2 or 3) before you join a team or post as a free agent.',
  too_low: 'Bronze and Silver players can’t join a team in HSL (rule 2.8). 8s are open to everyone.',
  too_high: 'Top 250 players can’t play in HSL (rule 2.8). 8s are open to everyone.',
}

export interface OnboardingFields {
  activision_id: string | null
  platform: Platform | null
  cod_rank: CodRank | null
  rank_exception_at: string | null
}

/** Every setup field filled in (rank included, whatever it is): the onboarding step is done. */
export function hasFinishedSetup(p: OnboardingFields | null | undefined): boolean {
  if (!p) return false
  return Boolean(p.activision_id && p.platform && p.cod_rank)
}

/** Mirrors public.is_profile_complete(): set up and with a rank that can play in the league. */
export function isProfileComplete(
  p: OnboardingFields | null | undefined,
  tierRequired = false,
  exceptionRequired = true,
): boolean {
  return hasFinishedSetup(p) && rankStatus(p?.cod_rank, p?.rank_exception_at, tierRequired, exceptionRequired) === 'eligible'
}

/** Turn database errors from profile saves into messages for people. */
export function profileErrorMessage(error: { code?: string; message: string }): string {
  if (error.code === '23505') return 'That Activision ID is already registered to another player.'
  if (error.code === '23514') return 'That doesn’t look like an Activision ID (Name#1234567).'
  if (error.code === 'P0001' || error.code === '42501') return error.message
  return 'Could not save your profile. Please try again.'
}
