<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, ref, useId, useTemplateRef, watch } from 'vue'
import { useRoute } from 'vue-router'
import { onClickOutside, onKeyStroke } from '@vueuse/core'
import { ChevronDown } from 'lucide-vue-next'
import type { NavGroup } from '@/config/site'
import { isItemActive, navIcons } from './navIcons'

/**
 * One category in the desktop header: a button that opens a panel of its pages. A mouse opens it by
 * hovering (it closes again on leaving); a click, tap or key press opens it until it's dismissed.
 * The header owns `open`, so only one category is ever open.
 */
const props = defineProps<{ group: NavGroup }>()
const open = defineModel<boolean>('open', { required: true })
const route = useRoute()
const id = useId()
const root = useTemplateRef<HTMLElement>('root')
const trigger = useTemplateRef<HTMLButtonElement>('trigger')
const panel = useTemplateRef<HTMLElement>('panel')

const active = computed(() => props.group.items.some((i) => isItemActive(i, route.path)))

const OPEN_DELAY_MS = 80
const CLOSE_DELAY_MS = 200
let timer: ReturnType<typeof setTimeout> | undefined
/** Opened by hovering, so leaving closes it. A click pins it. */
let hovering = false

function links(): HTMLElement[] {
  return Array.from(panel.value?.querySelectorAll<HTMLElement>('a') ?? [])
}
async function focusFirst() {
  await nextTick()
  links()[0]?.focus()
}
/**
 * Clicking the section that's already in the address doesn't navigate, so scroll back to it here.
 */
function onLink(to: string) {
  close()
  if (to === route.fullPath && to.includes('#')) document.getElementById(to.split('#')[1]!)?.scrollIntoView({ block: 'start' })
}
/** How far the panel moves left to stay on the screen. */
const shift = ref(0)
async function keepOnScreen() {
  await nextTick()
  if (!root.value || !panel.value) return
  const right = root.value.getBoundingClientRect().left + panel.value.offsetWidth
  shift.value = Math.max(0, right + 16 - document.documentElement.clientWidth)
}
function close(refocus = false) {
  clearTimeout(timer)
  open.value = false
  if (refocus) trigger.value?.focus()
}

function onEnter(e: PointerEvent) {
  if (e.pointerType !== 'mouse') return
  clearTimeout(timer)
  if (open.value) return
  timer = setTimeout(() => {
    hovering = true
    open.value = true
  }, OPEN_DELAY_MS)
}
function onLeave(e: PointerEvent) {
  if (e.pointerType !== 'mouse') return
  clearTimeout(timer)
  if (hovering) timer = setTimeout(() => close(), CLOSE_DELAY_MS)
}
function onClick(e: MouseEvent) {
  clearTimeout(timer)
  // Clicking a menu that hovering just opened keeps it open instead of closing it again.
  if (open.value && !hovering) return close()
  hovering = false
  open.value = true
  // `detail` is 0 for a key press: move on to the links.
  if (e.detail === 0) void focusFirst()
}
function onTriggerDown() {
  clearTimeout(timer)
  hovering = false
  open.value = true
  void focusFirst()
}
function onPanelKey(e: KeyboardEvent) {
  const items = links()
  const i = items.indexOf(document.activeElement as HTMLElement)
  if (e.key === 'ArrowDown') items[(i + 1) % items.length]?.focus()
  else if (e.key === 'ArrowUp') items[(i - 1 + items.length) % items.length]?.focus()
  else if (e.key === 'Home') items[0]?.focus()
  else if (e.key === 'End') items[items.length - 1]?.focus()
  else return
  e.preventDefault()
}
/** Tabbing out of the category closes it. */
function onFocusOut(e: FocusEvent) {
  const to = e.relatedTarget as Node | null
  if (open.value && to && !root.value?.contains(to)) close()
}

watch(open, (v) => {
  if (v) void keepOnScreen()
  else hovering = false
})
onClickOutside(root, () => open.value && close())
onKeyStroke('Escape', () => open.value && close(root.value?.contains(document.activeElement)))
onBeforeUnmount(() => clearTimeout(timer))
</script>

<template>
  <li ref="root" class="relative flex" @pointerenter="onEnter" @pointerleave="onLeave" @focusout="onFocusOut">
    <button
      ref="trigger"
      type="button"
      class="nav-link gap-1"
      :class="active ? 'is-active' : open ? 'text-text!' : ''"
      :aria-expanded="open"
      :aria-controls="`${id}-panel`"
      @click="onClick"
      @keydown.down.prevent="onTriggerDown"
    >
      {{ group.label }}
      <ChevronDown class="size-3.5 transition-transform" :class="open ? 'rotate-180' : ''" aria-hidden="true" />
    </button>
    <div
      v-show="open"
      :id="`${id}-panel`"
      ref="panel"
      class="chamfer absolute top-full z-40 mt-px border border-line-strong bg-surface-2 py-1.5 shadow-pop [--chamfer-line:var(--color-line-strong)]"
      :class="group.lists ? 'w-[min(38rem,calc(100vw-2rem))]' : 'w-72'"
      :style="{ left: `${-shift}px` }"
      @keydown="onPanelKey"
    >
      <ul :aria-label="group.label" :class="group.lists ? 'grid grid-cols-3' : ''">
        <li v-for="item in group.items" :key="item.to">
          <RouterLink
            :to="item.to"
            class="group flex items-start gap-3 px-4 py-2.5 hover:bg-surface-3 focus-visible:bg-surface-3 focus-visible:outline-offset-[-2px]"
            :aria-current="isItemActive(item, route.path) ? 'page' : undefined"
            @click="close()"
          >
            <component
              :is="navIcons[item.icon]"
              class="mt-0.5 size-4 shrink-0 group-hover:text-text"
              :class="isItemActive(item, route.path) ? 'text-text' : 'text-faint'"
              aria-hidden="true"
            />
            <span class="min-w-0 flex-1">
              <span class="block text-sm font-semibold text-text">{{ item.label }}</span>
              <span class="block text-xs text-muted">{{ item.hint }}</span>
            </span>
            <span v-if="isItemActive(item, route.path)" class="mt-2 size-1.5 shrink-0 bg-text" aria-hidden="true" />
          </RouterLink>
        </li>
      </ul>
      <div v-if="group.lists" class="mt-1.5 grid grid-cols-2 border-t border-line-strong pt-3 pb-1.5">
        <div v-for="(list, n) in group.lists" :key="list.label">
          <p :id="`${id}-list-${n}`" class="eyebrow px-4 pb-1 text-faint">{{ list.label }}</p>
          <ul :aria-labelledby="`${id}-list-${n}`">
            <li v-for="link in list.links" :key="link.to">
              <RouterLink
                :to="link.to"
                class="block px-4 py-2 text-sm hover:bg-surface-3 hover:text-text focus-visible:bg-surface-3 focus-visible:outline-offset-[-2px]"
                :class="route.fullPath === link.to ? 'font-semibold text-text' : 'text-muted'"
                @click="onLink(link.to)"
              >
                {{ link.label }}
              </RouterLink>
            </li>
          </ul>
        </div>
      </div>
    </div>
  </li>
</template>
