import { ref, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { supabase } from '@/lib/supabase'
import type { ReturningTeam } from '@/lib/returningTeam'

/**
 * Last season's team the viewer can bring back, or null. Pass `enabled` false when there's nothing to ask
 * (no signups, or already on a team). A failed read offers nothing: creating a team still works.
 */
export function useReturningTeam(enabled: MaybeRefOrGetter<boolean>) {
  const returning = ref<ReturningTeam | null>(null)
  const loading = ref(true)
  async function load() {
    if (!toValue(enabled)) {
      returning.value = null
      loading.value = false
      return
    }
    loading.value = true
    const { data } = await supabase.rpc('my_returning_team')
    returning.value = (data ?? null) as unknown as ReturningTeam | null
    loading.value = false
  }
  watch(() => toValue(enabled), () => void load(), { immediate: true })
  return { returning, loading, reload: load }
}
