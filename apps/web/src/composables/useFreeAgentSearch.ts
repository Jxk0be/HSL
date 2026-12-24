import { ref, watch, type Ref } from 'vue'
import { watchDebounced } from '@vueuse/core'
import { supabase } from '@/lib/supabase'
import type { Platform } from '@/lib/teams'
import { playerName } from '@/lib/players'

export interface FreeAgentResult {
  id: string
  name: string
  avatarUrl: string | null
  activisionId: string | null
  platform: Platform | null
  callingCard: string | null
}

/** A player who matches the search but can't be invited, and why. */
export interface BlockedPlayer {
  id: string
  name: string
  avatarUrl: string | null
  activisionId: string | null
  reason: string
}

/**
 * Debounced search for players a captain can invite: anyone with a finished profile who isn't on a
 * team this season (invitable_players), whether or not they list themselves on the Free Agents page.
 * `blocked` lists matches who can't be invited, with the reason.
 */
export function useFreeAgentSearch(query: Ref<string>, limit = 8) {
  const results = ref<FreeAgentResult[]>([])
  const blocked = ref<BlockedPlayer[]>([])
  const loading = ref(false)

  async function search(raw: string) {
    const q = raw.trim()
    if (q.length < 2) {
      results.value = []
      blocked.value = []
      loading.value = false
      return
    }
    loading.value = true
    const [{ data }, { data: left }] = await Promise.all([
      supabase.rpc('invitable_players', { p_search: q, p_limit: limit }),
      supabase.rpc('invite_search_blocked', { p_search: q }),
    ])
    if (raw !== query.value) return // a newer search is on its way
    results.value = (data ?? []).map((r) => ({
      id: r.id,
      name: playerName({ discordUsername: r.discord_username, activisionId: r.activision_id }),
      avatarUrl: r.avatar_url,
      activisionId: r.activision_id,
      platform: r.platform,
      callingCard: r.calling_card,
    }))
    blocked.value = (left ?? []).map((r) => ({
      id: r.id,
      name: playerName({ discordUsername: r.discord_username, activisionId: r.activision_id }),
      avatarUrl: r.avatar_url,
      activisionId: r.activision_id,
      reason: r.reason,
    }))
    loading.value = false
  }

  watch(query, (q) => {
    if (q.trim().length >= 2) loading.value = true
  })
  watchDebounced(query, search, { debounce: 250 })
  return { results, blocked, loading, search: () => search(query.value) }
}
