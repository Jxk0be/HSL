import { onBeforeUnmount, onMounted, ref, shallowRef } from 'vue'
import { LOADER_SCENES, type LoaderSceneName } from '@/lib/loaderScene'

/**
 * One clock for every loader on screen. When one loader hands over to the next (app splash → page →
 * panel), the animation carries on instead of starting over; after a pause it starts from zero
 * with a scene picked at random.
 */
const HANDOVER_MS = 500

const elapsed = ref(0)
const seed = shallowRef(Math.floor(Math.random() * 1000))
const randomScene = () => LOADER_SCENES[Math.floor(Math.random() * LOADER_SCENES.length)] ?? 'gunfight'
const sceneName = shallowRef<LoaderSceneName>(randomScene())
let users = 0
let frame = 0
let epoch = 0
let lastSeen = -Infinity

function tick(now: number) {
  elapsed.value = Math.max(0, now - epoch)
  lastSeen = now
  frame = requestAnimationFrame(tick)
}

/** `run` false (reduced motion) leaves the clock alone. */
export function useLoaderClock(run: boolean) {
  // Read during setup so the first frame already knows whether this is a handover.
  const now = performance.now()
  const handover = users > 0 || now - lastSeen < HANDOVER_MS
  if (run && !handover) {
    epoch = now
    elapsed.value = 0
    seed.value = Math.floor(Math.random() * 1000)
    sceneName.value = randomScene()
  }
  let mounted = false
  onMounted(() => {
    if (!run) return
    mounted = true
    if (users++ === 0) frame = requestAnimationFrame(tick)
  })
  onBeforeUnmount(() => {
    if (!mounted) return
    if (--users === 0) cancelAnimationFrame(frame)
  })
  return { elapsed, seed, sceneName, handover }
}
