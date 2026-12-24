import { defineStore } from 'pinia'
import { computed, ref } from 'vue'
import type { Session } from '@supabase/supabase-js'
import { supabase } from '@/lib/supabase'
import type { Database } from '@/types/database'
import { hasFinishedSetup, isProfileComplete, needsCrimsonTier as isLegacyCrimson, rankStatus as toRankStatus } from '@/lib/validation/profile'
import { topRoleLabel } from '@/lib/roles'

type StaffRole = Database['public']['Enums']['staff_role']
type ProfileRow = Database['public']['Tables']['profiles']['Row']

/** Every profile column except discord_id (hidden from the API by column privileges). */
export const PROFILE_COLUMNS =
  'id, discord_username, avatar_url, activision_id, platform, age_confirmed_at, controller_confirmed_at, is_free_agent, is_player, cod_rank, rank_exception_at, banned_until, created_at, updated_at, bio, main_role, profile_color, twitch_handle, youtube_handle, x_handle, tiktok_handle, calling_card, stream_url, discord_dms'
export type MyProfile = Omit<ProfileRow, 'discord_id' | 'discord_synced_at' | 'discord_profile_checked_at' | 'rank_exception_by' | 'favorite_weapon'>

export interface MyTeam {
  id: string
  name: string
  tag: string
  logo_url: string | null
  status: Database['public']['Enums']['team_status']
  role: Database['public']['Enums']['member_role']
  isCaptain: boolean
  isCoCaptain: boolean
  seasonName: string
  seasonId: string
  divisionId: string | null
}

const ACTIVE_SEASON = ['signups', 'regular', 'playoffs'] as const

/**
 * Session, profile, staff roles and current-season team. Loaded on app start and whenever the
 * signed-in user changes. Stores may import `supabase`; components go through stores/composables.
 */
export const useAuthStore = defineStore('auth', () => {
  const session = ref<Session | null>(null)
  const roles = ref<StaffRole[]>([])
  const profile = ref<MyProfile | null>(null)
  const team = ref<MyTeam | null>(null)
  /** True when the profile request itself failed (not "no profile yet"), so pages can show an error instead of loading forever. */
  const profileError = ref(false)
  const ready = ref(false)
  /** In the league Discord server? null = not checked yet (the role sync records it). */
  const inDiscord = ref<boolean | null>(null)
  /** The active season requires Crimson 1/2/3 (crimson_tier_required(); false for Season 1). */
  const crimsonTierRequired = ref(false)
  /** Season 1 yes, Season 2 on no: Iridescent needs an Admin-approved exception (rule 2.9). */
  const iridescentExceptionRequired = ref(true)
  /** The two rules above have been answered (they never hold up a page, see refresh()). */
  const rankRulesLoaded = ref(false)
  let initPromise: Promise<void> | null = null

  const user = computed(() => session.value?.user ?? null)
  const isSignedIn = computed(() => user.value !== null)

  const displayName = computed(() => {
    if (profile.value?.discord_username) return profile.value.discord_username
    const meta = user.value?.user_metadata ?? {}
    const claims = (meta.custom_claims ?? {}) as Record<string, unknown>
    const name = claims.global_name ?? meta.full_name ?? meta.name ?? meta.user_name
    return typeof name === 'string' ? name : 'Player'
  })
  const avatarUrl = computed(() => {
    if (profile.value?.avatar_url) return profile.value.avatar_url
    const url = user.value?.user_metadata?.avatar_url
    return typeof url === 'string' ? url : null
  })

  // Stored roles keep the BIL names; labels come from roleLabel() in lib/roles.ts.
  /** Admin (staff_roles 'owner'): everything, including seasons, divisions, user roles and Discord settings. */
  const isOwner = computed(() => roles.value.includes('owner'))
  /** Admin or Staff (staff_roles 'owner' or 'admin'): every league staff action (queues, content, schedules). */
  const isAdmin = computed(() => isOwner.value || roles.value.includes('admin'))
  /** Caster (staff_roles 'caster'). */
  const isCaster = computed(() => roles.value.includes('caster'))
  /** Integrity Director (staff_roles 'integrity') or Admin: the Player Integrity tab. */
  const isIntegrity = computed(() => isOwner.value || roles.value.includes('integrity'))
  /** Any staff role: Admin, Staff, Integrity Director or Caster. */
  const isStaff = computed(() => roles.value.length > 0)
  /** Label of the highest role ("Admin", "Staff", "Caster"), or null for players. */
  const roleName = computed(() => topRoleLabel(roles.value))

  /** False for non-playing accounts (league staff who don't play; only an Admin can switch it). */
  const isPlayer = computed(() => profile.value?.is_player !== false)
  // Staff-only accounts skip the player setup (Activision ID, platform and rank).
  // A player who has set everything up (rank included) is onboarded even if their rank can't play
  // in the league yet; canPlay / rankStatus say whether it can (rules 2.8–2.9).
  const isOnboarded = computed(() => !isPlayer.value || hasFinishedSetup(profile.value))
  /** Can join or create a team: mirrors public.is_profile_complete(). */
  const canPlay = computed(() => isPlayer.value && isProfileComplete(profile.value, crimsonTierRequired.value, iridescentExceptionRequired.value))
  const rankStatus = computed(() =>
    toRankStatus(profile.value?.cod_rank, profile.value?.rank_exception_at, crimsonTierRequired.value, iridescentExceptionRequired.value),
  )
  /** A player still on the old single Crimson, who should choose Crimson 1, 2 or 3. */
  const needsCrimsonTier = computed(() => isPlayer.value && isLegacyCrimson(profile.value?.cod_rank))
  const bannedUntil = computed(() => {
    const until = profile.value?.banned_until
    return until && new Date(until).getTime() > Date.now() ? new Date(until) : null
  })
  const isBanned = computed(() => bannedUntil.value !== null)

  /** undefined = the read failed. */
  async function fetchRoles(uid: string): Promise<StaffRole[] | undefined> {
    const { data, error } = await supabase.from('staff_roles').select('role').eq('user_id', uid).order('role')
    return error ? undefined : data.map((r) => r.role)
  }

  async function loadProfile(uid: string) {
    const { data, error } = await supabase.from('profiles').select(PROFILE_COLUMNS).eq('id', uid).maybeSingle()
    profileError.value = Boolean(error)
    if (error) console.error('profile load failed', error)
    profile.value = data
  }

  /** The current-season team, null without one; undefined = the read failed. */
  async function fetchTeam(uid: string): Promise<MyTeam | null | undefined> {
    const { data, error } = await supabase
      .from('team_members')
      .select(
        'role, team:teams!inner(id, name, tag, logo_url, status, captain_id, co_captain_id, co_captain_2_id, season_id, division_id, season:seasons!inner(name, status))',
      )
      .eq('user_id', uid)
      .is('left_at', null)
      .eq('is_emergency', false)
    if (error) return undefined
    const row = data.find((r) =>
      (ACTIVE_SEASON as readonly string[]).includes(r.team.season.status),
    )
    return row
      ? {
          id: row.team.id,
          name: row.team.name,
          tag: row.team.tag,
          logo_url: row.team.logo_url,
          status: row.team.status,
          role: row.role,
          isCaptain: row.team.captain_id === uid,
          isCoCaptain: row.team.co_captain_id === uid || row.team.co_captain_2_id === uid,
          seasonName: row.team.season.name,
          seasonId: row.team.season_id,
          divisionId: row.team.division_id,
        }
      : null
  }

  async function loadAccess(uid: string) {
    const [nextRoles, nextTeam] = await Promise.all([fetchRoles(uid), fetchTeam(uid)])
    roles.value = nextRoles ?? []
    team.value = nextTeam ?? null
  }

  /**
   * Catch changes someone else made while this tab was open (made co-captain, added to a team, given a
   * staff role). Quiet: a failed read changes nothing, and neither does an unchanged answer, so pages
   * watching the team don't reload for nothing.
   */
  async function refreshAccess() {
    const uid = session.value?.user.id
    if (!uid || !ready.value) return
    const [nextRoles, nextTeam] = await Promise.all([fetchRoles(uid), fetchTeam(uid)])
    if (session.value?.user.id !== uid) return
    if (nextRoles && JSON.stringify(nextRoles) !== JSON.stringify(roles.value)) roles.value = nextRoles
    if (nextTeam !== undefined && JSON.stringify(nextTeam) !== JSON.stringify(team.value)) team.value = nextTeam
  }

  /** The active season's rank rules (public, so they load for everyone, signed in or not). */
  async function loadSeasonRankRules() {
    const [tier, exception] = await Promise.all([
      supabase.rpc('crimson_tier_required'),
      supabase.rpc('iridescent_exception_required'),
    ])
    crimsonTierRequired.value = !tier.error && tier.data === true
    // On a failed read keep asking for the exception (the database decides anyway).
    iridescentExceptionRequired.value = exception.error ? true : exception.data === true
    rankRulesLoaded.value = true
  }

  async function loadDiscordPresence() {
    const uid = session.value?.user.id
    const { data } = await supabase.rpc('my_discord_presence')
    // Signed out (or someone else signed in) meanwhile.
    if (session.value?.user.id !== uid) return
    inDiscord.value = data?.[0]?.in_server ?? null
  }

  /**
   * Ask the bot to look the player up in the Discord server again, then re-read the result.
   * Throttled in the database (1 minute while they're not in the server, else 10 minutes).
   * Returns the new status.
   */
  async function recheckDiscord(): Promise<boolean | null> {
    const { data: queued } = await supabase.rpc('request_my_discord_sync')
    if (queued) {
      // The sync runs in an Edge Function; give it a moment, then read the result a few times.
      for (const wait of [2500, 3500, 5000]) {
        await new Promise((r) => setTimeout(r, wait))
        await loadDiscordPresence()
        if (inDiscord.value) break
      }
    } else {
      await loadDiscordPresence()
    }
    return inDiscord.value
  }

  /** Reload everything about the signed-in user (after saving the profile, joining a team, ...). */
  async function refresh() {
    const uid = session.value?.user.id
    // Pages wait for refresh() on the first visit, so it only waits for what they can't start without.
    const rankRules = loadSeasonRankRules().catch(() => undefined)
    if (!uid) {
      roles.value = []
      profile.value = null
      team.value = null
      inDiscord.value = null
      return
    }
    void loadDiscordPresence().catch(() => undefined)
    await Promise.all([loadAccess(uid), loadProfile(uid)])
    // The rules only change what a Crimson (no tier) or Iridescent player may do: they wait, so they
    // never see a wrong notice. They don't matter for anyone else's account.
    const rank = profile.value?.cod_rank
    if (rank === 'crimson' || rank === 'iridescent') await rankRules
    // Catch up Discord roles (and the in-server check) for players who joined the server after
    // logging in. Throttled in the database; runs in the background.
    void recheckDiscord().catch(() => undefined)
  }

  /** Load the current session once; safe to call from guards and components. */
  function init() {
    initPromise ??= (async () => {
      const { data } = await supabase.auth.getSession()
      session.value = data.session
      await refresh()
      ready.value = true
      supabase.auth.onAuthStateChange((_event, next) => {
        const changedUser = next?.user.id !== session.value?.user.id
        session.value = next
        // Don't await Supabase calls inside the auth callback (it can deadlock the client).
        if (changedUser) setTimeout(() => void refresh(), 0)
      })
    })()
    return initPromise
  }

  /**
   * Discord OAuth. Supabase needs the account email to create the user (it is never shown or
   * stored in public tables), so we ask for `identify email`.
   */
  async function signInWithDiscord(nextPath = '/') {
    const next = encodeURIComponent(nextPath)
    const { error } = await supabase.auth.signInWithOAuth({
      provider: 'discord',
      options: {
        scopes: 'identify email',
        redirectTo: `${window.location.origin}/auth/callback?next=${next}`,
      },
    })
    if (error) throw error
  }

  async function signOut() {
    await supabase.auth.signOut()
    session.value = null
    roles.value = []
    profile.value = null
    team.value = null
    inDiscord.value = null
  }

  return {
    session,
    user,
    roles,
    profile,
    profileError,
    team,
    ready,
    inDiscord,
    crimsonTierRequired,
    iridescentExceptionRequired,
    rankRulesLoaded,
    needsCrimsonTier,
    recheckDiscord,
    isSignedIn,
    displayName,
    avatarUrl,
    isOwner,
    isAdmin,
    isCaster,
    isIntegrity,
    isStaff,
    roleName,
    isPlayer,
    isOnboarded,
    canPlay,
    rankStatus,
    isBanned,
    bannedUntil,
    init,
    refresh,
    refreshAccess,
    signInWithDiscord,
    signOut,
  }
})
