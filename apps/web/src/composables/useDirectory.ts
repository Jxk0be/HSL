import { computed, ref, watch, type MaybeRefOrGetter, toValue } from 'vue'
import { watchDebounced } from '@vueuse/core'
import { supabase } from '@/lib/supabase'
import type { CodRank } from '@/lib/validation/profile'
import { useAuthStore } from '@/stores/auth'
import type { MemberRole, Platform } from '@/lib/teams'
import { PAGE_SIZE, playerName, type FreeAgentRole } from '@/lib/players'

export interface FreeAgentCard {
  id: string
  name: string
  discordUsername: string | null
  avatarUrl: string | null
  activisionId: string | null
  platform: Platform | null
  role: string | null
  availability: string | null
  note: string | null
  postId: string | null
  postedAt: string | null
  /** Equipped calling card id, or null. */
  callingCard: string | null
  /** The division their rank belongs in (only while the active season has 2+ divisions). */
  divisionId: string | null
  divisionName: string | null
}

export interface DirectoryPlayer {
  id: string
  name: string
  discordUsername: string | null
  avatarUrl: string | null
  activisionId: string | null
  platform: Platform | null
  isFreeAgent: boolean
  banned: boolean
  team: { id: string; name: string; tag: string; logoUrl: string | null } | null
  teamRole: MemberRole | null
  isCaptain: boolean
  isCoCaptain: boolean
  /** Equipped calling card id, or null. */
  callingCard: string | null
}

/** Paginated, filterable Free Agents board (30 per page). Reloads when the viewer signs in/out. */
export function useFreeAgentBoard() {
  const auth = useAuthStore()
  const search = ref('')
  const platform = ref<Platform | ''>('')
  const role = ref<FreeAgentRole | ''>('')
  /** Division id, or '' for every division. */
  const division = ref('')
  const page = ref(0)
  const rows = ref<FreeAgentCard[]>([])
  const total = ref(0)
  const loading = ref(true)
  const error = ref<string | null>(null)

  async function load() {
    loading.value = true
    const { data, error: err } = await supabase.rpc('free_agent_board', {
      p_search: search.value.trim() || undefined,
      p_platform: platform.value || undefined,
      p_role: role.value || undefined,
      p_limit: PAGE_SIZE,
      p_offset: page.value * PAGE_SIZE,
      p_division: division.value || undefined,
    })
    loading.value = false
    error.value = err ? 'Could not load free agents.' : null
    total.value = Number(data?.[0]?.total_count ?? 0)
    rows.value = (data ?? []).map((r) => ({
      id: r.id,
      name: playerName({ discordUsername: r.discord_username, activisionId: r.activision_id }),
      discordUsername: r.discord_username,
      avatarUrl: r.avatar_url,
      activisionId: r.activision_id,
      platform: r.platform,
      role: r.preferred_role,
      availability: r.availability,
      note: r.note,
      postId: r.post_id,
      postedAt: r.posted_at,
      callingCard: r.calling_card,
      divisionId: r.division_id,
      divisionName: r.division_name,
    }))
  }

  watch([platform, role, division], () => {
    page.value = 0
    void load()
  })
  watchDebounced(search, () => {
    page.value = 0
    void load()
  }, { debounce: 250 })
  watch(page, load)
  watch(() => auth.isSignedIn, load, { immediate: true })

  const pages = computed(() => Math.max(1, Math.ceil(total.value / PAGE_SIZE)))
  return { search, platform, role, division, page, pages, rows, total, loading, error, reload: load }
}

function mapPlayer(r: {
  id: string
  discord_username: string | null
  avatar_url: string | null
  activision_id: string | null
  platform: Platform | null
  is_free_agent: boolean
  banned: boolean
  team_id: string | null
  team_name: string | null
  team_tag: string | null
  team_logo_url: string | null
  team_role: MemberRole | null
  is_captain: boolean
  is_co_captain: boolean
  calling_card: string | null
}): DirectoryPlayer {
  return {
    id: r.id,
    name: playerName({ discordUsername: r.discord_username, activisionId: r.activision_id }),
    discordUsername: r.discord_username,
    avatarUrl: r.avatar_url,
    activisionId: r.activision_id,
    platform: r.platform,
    isFreeAgent: r.is_free_agent,
    banned: r.banned,
    team:
      r.team_id && r.team_name && r.team_tag
        ? { id: r.team_id, name: r.team_name, tag: r.team_tag, logoUrl: r.team_logo_url }
        : null,
    teamRole: r.team_role,
    isCaptain: r.is_captain,
    isCoCaptain: r.is_co_captain,
    callingCard: r.calling_card,
  }
}

const DIRECTORY_PAGE = 60
const directoryPage = (offset: number) => supabase.rpc('player_directory', { p_limit: DIRECTORY_PAGE, p_offset: offset })

/** Every registered player (60 per request). */
export async function loadAllPlayers(): Promise<DirectoryPlayer[]> {
  const first = await directoryPage(0)
  if (first.error) throw first.error
  const total = Number(first.data[0]?.total_count ?? 0)
  const offsets = Array.from({ length: Math.max(0, Math.ceil(total / DIRECTORY_PAGE) - 1) }, (_, i) => (i + 1) * DIRECTORY_PAGE)
  const byId = new Map<string, DirectoryPlayer>()
  for (const page of [first, ...(await Promise.all(offsets.map(directoryPage)))]) {
    if (page.error) throw page.error
    for (const r of page.data) byId.set(r.id, mapPlayer(r))
  }
  return [...byId.values()]
}

/** The Players page: everyone at once, filtered in the browser. Reloads when the viewer signs in/out. */
export function usePlayerDirectory() {
  const auth = useAuthStore()
  const players = ref<DirectoryPlayer[]>([])
  const loading = ref(true)
  const error = ref<string | null>(null)

  async function load() {
    loading.value = true
    try {
      players.value = await loadAllPlayers()
      error.value = null
    } catch {
      error.value = 'Could not load players.'
    }
    loading.value = false
  }
  watch(() => auth.isSignedIn, load, { immediate: true })
  return { players, loading, error }
}

/** One player for the player page. */
export function usePlayer(id: MaybeRefOrGetter<string | null | undefined>) {
  const auth = useAuthStore()
  const player = ref<DirectoryPlayer | null>(null)
  /** Ranked-play rank (rules 2.8–2.9), public. */
  const rank = ref<{ rank: CodRank | null; exceptionAt: string | null } | null>(null)
  /** What the player chose to show (My profile → Customize). */
  const extras = ref<PlayerExtras | null>(null)
  /** Their active free agent post (role, availability, note), if any. */
  const freeAgentPost = ref<PlayerFreeAgentPost | null>(null)
  const loading = ref(true)

  async function load() {
    const playerId = toValue(id)
    if (!playerId) {
      player.value = null
      rank.value = null
      freeAgentPost.value = null
      loading.value = false
      return
    }
    loading.value = true
    const [{ data }, { data: r }, { data: fa }] = await Promise.all([
      supabase.rpc('player_directory', { p_player_id: playerId, p_limit: 1 }),
      supabase
        .from('profiles')
        .select('cod_rank, rank_exception_at, bio, main_role, profile_color, twitch_handle, youtube_handle, x_handle, tiktok_handle, calling_card')
        .eq('id', playerId)
        .maybeSingle(),
      supabase
        .from('free_agent_posts')
        .select('preferred_role, availability, note, updated_at')
        .eq('user_id', playerId)
        .eq('active', true)
        .order('updated_at', { ascending: false })
        .limit(1)
        .maybeSingle(),
    ])
    freeAgentPost.value = fa ? { role: fa.preferred_role, availability: fa.availability, note: fa.note, updatedAt: fa.updated_at } : null
    player.value = data?.[0] ? mapPlayer(data[0]) : null
    rank.value = r ? { rank: r.cod_rank, exceptionAt: r.rank_exception_at } : null
    extras.value = r
      ? {
          bio: r.bio,
          mainRole: r.main_role,
          color: r.profile_color,
          callingCard: r.calling_card,
          socials: { twitch: r.twitch_handle, youtube: r.youtube_handle, x: r.x_handle, tiktok: r.tiktok_handle },
        }
      : null
    loading.value = false
  }

  watch([() => toValue(id), () => auth.isSignedIn], load, { immediate: true })
  return { player, rank, extras, freeAgentPost, loading }
}

export interface PlayerFreeAgentPost {
  role: string | null
  availability: string | null
  note: string | null
  updatedAt: string
}

export interface PlayerExtras {
  bio: string | null
  mainRole: string | null
  color: string | null
  /** Equipped calling card id (config/callingCards.ts), or null. */
  callingCard: string | null
  socials: Record<'twitch' | 'youtube' | 'x' | 'tiktok', string | null>
}
