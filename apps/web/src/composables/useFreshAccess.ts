import { watch } from 'vue'
import { useEventListener } from '@vueuse/core'
import { useRoute } from 'vue-router'
import { useAuthStore } from '@/stores/auth'

/** Two small reads, so at most this often. */
const CHECK_EVERY_MS = 30_000

/**
 * Keeps the signed-in user's team and roles current in a tab that stays open: read again when they
 * change pages or come back to the window (focus covers Discord on a second screen, where the tab never
 * gets hidden). Without it a new co-captain sees no captain buttons until they reload. Call once, in App.vue.
 */
export function useFreshAccess() {
  const auth = useAuthStore()
  const route = useRoute()
  let checkedAt = Date.now() // the store has just loaded everything

  function check() {
    if (!auth.isSignedIn || document.visibilityState !== 'visible' || Date.now() - checkedAt < CHECK_EVERY_MS) return
    checkedAt = Date.now()
    void auth.refreshAccess().catch(() => undefined)
  }

  watch(() => route.path, check)
  useEventListener(window, 'focus', check)
  useEventListener(document, 'visibilitychange', check)
}
