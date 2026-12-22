import { ref, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { seasonTrophies, type SeasonTrophy } from '@/lib/trophies'
import { supabase } from '@/lib/supabase'

/** The seasons a player won (newest first), for the Trophy case. Public. A failed read shows none. */
export function usePlayerTrophies(userId: MaybeRefOrGetter<string | null | undefined>) {
  const trophies = ref<SeasonTrophy[]>([])
  const loading = ref(true)
  async function load() {
    const id = toValue(userId)
    trophies.value = []
    loading.value = Boolean(id)
    if (!id) return
    const [spots, titles, hall] = await Promise.all([
      supabase
        .from('team_members')
        .select('left_at, team:teams!inner(id, name, tag, logo_url), season:seasons!inner(id, name, ended_at)')
        .eq('user_id', id)
        .eq('is_emergency', false),
      supabase.from('season_champions_v').select('season_id, team_id'),
      supabase.rpc('hall_of_champions'),
    ])
    if (id !== toValue(userId)) return
    trophies.value = seasonTrophies(spots.data ?? [], titles.data ?? [], hall.data ?? [])
    loading.value = false
  }
  watch(() => toValue(userId), load, { immediate: true })
  return { trophies, loading }
}
