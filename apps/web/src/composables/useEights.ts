import { onScopeDispose, ref, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { useDocumentVisibility } from '@vueuse/core'
import type { EightsCard } from '@/lib/eightsTiers'
import { supabase } from '@/lib/supabase'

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
