import { onScopeDispose, watch } from 'vue'
import { useDocumentVisibility } from '@vueuse/core'
import { useRoute } from 'vue-router'
import { cardsOpenedBetween } from '@/composables/useCallingCards'
import { useToast } from '@/composables/useToast'
import { pageLoad } from '@/lib/pageLoad'
import { supabase } from '@/lib/supabase'
import { unlockNotices, type UnlockNews } from '@/lib/unlockNews'
import { useAuthStore } from '@/stores/auth'

/** The database works out unlocks every 2 minutes, so asking more often finds nothing new. */
const CHECK_EVERY_MS = 2 * 60_000
/** Let a new page settle first: its loading screen can still come up right after a navigation. */
const SETTLE_MS = 800

/**
 * Tells the signed-in player what they unlocked: checked when they arrive, change pages or come back to
 * the tab. Reading it marks it as seen, so it's only read once it can be shown: the tab is in view and
 * the loading screen is gone. Call once, in App.vue.
 */
export function useUnlockNews() {
  const auth = useAuthStore()
  const route = useRoute()
  const toast = useToast()
  const visibility = useDocumentVisibility()
  let checkedAt = 0
  let timer: ReturnType<typeof setTimeout> | undefined

  const canShow = () => !!auth.user && visibility.value === 'visible' && !pageLoad.covered.value

  async function check() {
    const id = auth.user?.id
    if (!id || !canShow()) return
    checkedAt = Date.now()
    const { data, error } = await supabase.rpc('take_unlock_news')
    if (error || id !== auth.user?.id) return
    const news = data as unknown as UnlockNews
    const cards = news.level ? await cardsOpenedBetween(news.from_level ?? 1, news.level) : []
    for (const n of unlockNotices(news, cards, id)) toast.unlock(n)
  }

  watch(
    () => [auth.user?.id, route.path, visibility.value, pageLoad.covered.value] as const,
    ([id], old) => {
      if (id !== old?.[0]) checkedAt = 0
      clearTimeout(timer)
      if (canShow() && Date.now() - checkedAt >= CHECK_EVERY_MS) timer = setTimeout(() => void check(), SETTLE_MS)
    },
    { immediate: true },
  )
  onScopeDispose(() => clearTimeout(timer))
}
