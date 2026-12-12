import { ref, watch } from 'vue'
import { supabase } from '@/lib/supabase'
import { useAuthStore } from '@/stores/auth'

/**
 * The one-time "we swapped your calling card" banner (table calling_card_resets): a row waits for each
 * player whose card needed a higher level than theirs. Dismissing deletes it, so it never comes back.
 */
export function useCardReset() {
  const auth = useAuthStore()
  const reset = ref<{ name: string; level: number } | null>(null)

  watch(
    () => auth.user?.id,
    async (id) => {
      reset.value = null
      if (!id) return
      const { data } = await supabase.from('calling_card_resets').select('card_name, min_level').eq('user_id', id).maybeSingle()
      if (data && id === auth.user?.id) reset.value = { name: data.card_name, level: data.min_level }
    },
    { immediate: true },
  )

  /** Hidden at once; if the delete fails it shows again on the next visit. */
  async function dismiss() {
    const id = auth.user?.id
    if (!id || !reset.value) return
    reset.value = null
    await supabase.from('calling_card_resets').delete().eq('user_id', id)
  }

  return { reset, dismiss }
}
