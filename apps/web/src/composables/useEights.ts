import { onScopeDispose, ref, toValue, watch, type MaybeRefOrGetter, type Ref } from 'vue'
import { useDocumentVisibility } from '@vueuse/core'
import type { EightsCard } from '@/lib/eightsTiers'
import { findFace, indexFaces, type EightsFace } from '@/lib/eightsFaces'
import { dbErrorMessage } from '@/lib/errors'
import { supabase } from '@/lib/supabase'
import { useAuthStore } from '@/stores/auth'
import { loadAllPlayers } from './useDirectory'

export type EightsTeamMethod = 'balanced' | 'random' | 'captains'

export interface EightsMatch {
  id: string
  number: number
  status?: 'voting' | 'drafting' | 'live'
  mode: string | null
  map: string | null
  /** 1 or 3 once the format vote is over (null for older matches, and while it's open). */
  best_of?: 1 | 3 | null
  /** 'format' = voting Best of 1 / 3 and teams; 'mode' = voting the mode (Best of 1) and teams. */
  vote_stage?: 'format' | 'mode'
  /** Best of 3: the maps in play order. */
  maps?: { number: number; mode: string; map: string }[]
  vote_ends_at?: string | null
  created_at?: string
  resolved_at?: string
  winner?: 'a' | 'b'
  /** How teams were made (null while the vote is open). */
  team_method?: EightsTeamMethod | null
  /** While drafting: whose pick it is and when it times out. */
  picking?: 'a' | 'b' | null
  pick_ends_at?: string | null
  captain_a?: string | null
  captain_b?: string | null
  /** Players without a team yet (voting, or left in the draft), highest Elo first. */
  pool?: { name: string; rating: number }[]
  /** Average Elo of each team (going into the match). */
  rating_a?: number | null
  rating_b?: number | null
  /** Average Elo change of each team once confirmed. */
  change_a?: number | null
  change_b?: number | null
  team_a: string[]
  team_b: string[]
}
export interface EightsLeader {
  user_id: string
  name: string
  wins: number
  losses: number
  played: number
  win_pct: number
  rating: number
  /** False until the player has min_games confirmed games ("Not ranked yet"). */
  ranked: boolean
}
export interface EightsState {
  queue_count: number
  queue: string[]
  min_games: number
  /** The Best of 3 modes in play order. */
  bo3_modes: string[]
  live: EightsMatch[]
  recent: EightsMatch[]
  leaderboard: EightsLeader[]
}

export const TEAM_METHOD_LABELS: Record<EightsTeamMethod, string> = {
  balanced: 'Balanced',
  random: 'Random',
  captains: 'Captains',
}

const POLL_MS = 15_000

/**
 * The public 8s state (queue size, live matches, results, leaderboard). The 8s tables aren't in the
 * realtime publication, so this polls every 15 seconds while the tab is visible.
 */
export function useEights() {
  const state = ref<EightsState | null>(null)
  const loading = ref(true)
  const error = ref<string | null>(null)
  const visibility = useDocumentVisibility()
  let timer: ReturnType<typeof setInterval> | undefined

  async function load() {
    const { data, error: err } = await supabase.rpc('eights_public_state')
    loading.value = false
    if (err) {
      error.value = 'Could not load 8s right now.'
      return
    }
    error.value = null
    state.value = data as unknown as EightsState
  }

  function start() {
    clearInterval(timer)
    timer = setInterval(() => void load(), POLL_MS)
  }
  watch(
    visibility,
    (v) => {
      if (v === 'visible') {
        void load()
        start()
      } else clearInterval(timer)
    },
    { immediate: true },
  )
  onScopeDispose(() => clearInterval(timer))
  return { state, loading, error, reload: load }
}

/**
 * The pictures for the 8s page: players' avatars and calling cards by name, and uploaded map art.
 * Decoration only: if it can't load, the page shows initials and the bundled map art.
 */
export function useEightsArt() {
  const auth = useAuthStore()
  const faces = ref<Map<string, EightsFace>>(new Map())
  const mapImages = ref<Map<string, string>>(new Map())
  const loading = ref(true)
  let latest = 0

  async function load() {
    const run = ++latest
    loading.value = true
    const [players, maps] = await Promise.all([loadAllPlayers().catch(() => []), supabase.from('maps').select('name, image_url')])
    if (run !== latest) return
    faces.value = indexFaces(players)
    mapImages.value = new Map((maps.data ?? []).flatMap((m) => (m.image_url ? [[m.name, m.image_url]] : [])))
    loading.value = false
  }
  // Discord names (what signed-in viewers see) come with the sign-in.
  watch(() => auth.isSignedIn, load, { immediate: true })
  return { face: (name: string) => findFace(faces.value, name), mapImages, loading }
}

export interface QueuedPlayer {
  user_id: string
  name: string
  joined_at: string
}

/**
 * The queue with player ids, for Admin and Staff to remove someone or clear it. Follows `state`, so it
 * reloads with the page's own polling. `players` is null until loaded (and if it can't be): show the
 * plain names then.
 */
export function useEightsQueueAdmin(enabled: MaybeRefOrGetter<boolean>, state: Ref<EightsState | null>, reload: () => Promise<void>) {
  const players = ref<QueuedPlayer[] | null>(null)
  const busy = ref<string | null>(null)
  let latest = 0

  async function load() {
    const run = ++latest
    if (!toValue(enabled)) {
      players.value = null
      return
    }
    const { data, error } = await supabase.rpc('admin_eights_queue')
    if (run === latest) players.value = error ? null : (data ?? [])
  }
  watch([() => toValue(enabled), state], () => void load(), { immediate: true })

  async function act(key: string, call: () => PromiseLike<{ error: { code?: string; message: string } | null }>) {
    if (busy.value) return null
    busy.value = key
    try {
      const { error } = await call()
      // Reload on a refusal too: it usually means the queue moved on.
      await reload()
      await load()
      return error ? { ok: false as const, message: dbErrorMessage(error) } : { ok: true as const }
    } finally {
      busy.value = null
    }
  }
  const remove = (userId: string) => act(userId, () => supabase.rpc('admin_eights_remove_from_queue', { p_user_id: userId }))
  const clear = () => act('all', () => supabase.rpc('admin_eights_clear_queue'))
  return { players, busy, remove, clear }
}

/** One player's 8s Elo, record and place. `card` is null with no confirmed game; check `failed` before saying "Unranked". */
export function useEightsPlayerCard(userId: MaybeRefOrGetter<string | null | undefined>) {
  const card = ref<EightsCard | null>(null)
  const loading = ref(true)
  const failed = ref(false)
  async function load() {
    const id = toValue(userId)
    card.value = null
    failed.value = false
    if (!id) {
      loading.value = false
      return
    }
    loading.value = true
    const { data, error } = await supabase.rpc('eights_player_card', { p_user_id: id })
    if (id !== toValue(userId)) return
    failed.value = !!error
    card.value = data?.[0] ?? null
    loading.value = false
  }
  watch(() => toValue(userId), load, { immediate: true })
  return { card, loading, failed }
}
