import { onBeforeUnmount, onMounted, ref, type Ref } from 'vue'

/**
 * Makes a sideways-scrolling row usable with a mouse: the wheel scrolls it sideways (only while it can still
 * move that way, so the page scrolls once it reaches an end) and `canLeft` / `canRight` say when to show arrow
 * buttons, which call `step(-1 | 1)`.
 */
export function useHorizontalScroll(el: Ref<HTMLElement | null>) {
  const canLeft = ref(false)
  const canRight = ref(false)

  function update() {
    const e = el.value
    if (!e) return
    canLeft.value = e.scrollLeft > 1
    canRight.value = e.scrollLeft + e.clientWidth < e.scrollWidth - 1
  }

  function onWheel(ev: WheelEvent) {
    const e = el.value
    if (!e || ev.ctrlKey || Math.abs(ev.deltaX) >= Math.abs(ev.deltaY)) return
    if ((ev.deltaY < 0 && !canLeft.value) || (ev.deltaY > 0 && !canRight.value)) return
    ev.preventDefault()
    e.scrollLeft += ev.deltaY
  }

  function step(dir: -1 | 1) {
    const e = el.value
    if (!e) return
    e.scrollBy({ left: dir * e.clientWidth * 0.7, behavior: 'smooth' })
  }

  let ro: ResizeObserver | null = null
  onMounted(() => {
    const e = el.value
    if (!e) return
    e.addEventListener('wheel', onWheel, { passive: false })
    e.addEventListener('scroll', update, { passive: true })
    ro = new ResizeObserver(update)
    ro.observe(e)
    update()
  })
  onBeforeUnmount(() => {
    el.value?.removeEventListener('wheel', onWheel)
    el.value?.removeEventListener('scroll', update)
    ro?.disconnect()
  })

  return { canLeft, canRight, step, update }
}
