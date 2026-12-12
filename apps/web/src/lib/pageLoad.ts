import { ref } from 'vue'

/**
 * Decides when the full-screen loading overlay (AppSplash) covers the site. It covers the first
 * visit and every page load, from the moment a page's loader appears until no page loader is left.
 * Once a page has arrived, later loading on it (a tab, a search) stays in place.
 *
 *  - begin():   a navigation landed. `cover` covers right away (first visit).
 *  - cover():   cover now, before the first page has landed.
 *  - enter():   a page loader mounted; call the returned function when it unmounts.
 */
/** One loader often hands over to the next (page → panel), so wait this long before uncovering. */
export const HANDOVER_MS = 60
/** How long a new page has to show its first loader before it counts as arrived. */
export const ARRIVE_MS = 500
/** Once it covers, it stays at least this long, so a fast load doesn't flash the cartoon. */
export const MIN_COVER_MS = 1000
/** Never trap anyone behind the overlay: after this the site shows, with the loader in the page. */
export const MAX_COVER_MS = 8000

export function createPageLoad() {
  const covered = ref(false)
  const label = ref('Loading…')
  let arriving = false
  let active = 0
  let coveredAt = 0
  let settle: ReturnType<typeof setTimeout> | undefined
  let limit: ReturnType<typeof setTimeout> | undefined

  function finish() {
    clearTimeout(settle)
    clearTimeout(limit)
    limit = undefined
    arriving = false
    covered.value = false
  }
  function settleIn(ms: number) {
    clearTimeout(settle)
    if (active > 0) return
    const left = covered.value ? coveredAt + MIN_COVER_MS - Date.now() : 0
    settle = setTimeout(finish, Math.max(ms, left))
  }
  function cover() {
    if (!covered.value) coveredAt = Date.now()
    covered.value = true
    limit ??= setTimeout(finish, MAX_COVER_MS)
  }

  function begin(opts: { cover?: boolean } = {}) {
    arriving = true
    // Each page gets its own time limit.
    clearTimeout(limit)
    limit = undefined
    if (opts.cover || covered.value || active > 0) cover()
    settleIn(covered.value ? HANDOVER_MS * 2 : ARRIVE_MS)
  }
  function enter(text: string) {
    active++
    if (arriving) {
      clearTimeout(settle)
      label.value = text
      cover()
    }
    let left = false
    return () => {
      if (left) return
      left = true
      active--
      if (arriving) settleIn(HANDOVER_MS)
    }
  }
  return { covered, label, cover, begin, enter }
}

/** The app's one instance. */
export const pageLoad = createPageLoad()
