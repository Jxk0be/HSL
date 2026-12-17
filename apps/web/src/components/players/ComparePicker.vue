<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, onMounted, ref, useId, watch } from 'vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import { useSiteSearch } from '@/composables/useSiteSearch'
import { scorePlayer, type SearchPlayer } from '@/lib/siteSearch'

/** Finds a player for the compare page from the site search's player index. */
const props = defineProps<{ label: string; exclude?: string | null }>()
const emit = defineEmits<{ pick: [id: string] }>()
const { index, prepare } = useSiteSearch()
onMounted(() => void prepare())

const id = useId()
const query = ref('')
const active = ref(0)
const focused = ref(false)
const input = ref<HTMLInputElement | null>(null)
const results = computed<SearchPlayer[]>(() => {
  const q = query.value.trim()
  if (!q || !index.value) return []
  return index.value.players
    .filter((p) => p.id !== props.exclude)
    .map((p) => ({ p, s: scorePlayer(q, p) }))
    .filter((x) => x.s > 0)
    .sort((a, b) => b.s - a.s)
    .slice(0, 6)
    .map((x) => x.p)
})

/**
 * The list is drawn on <body>, fixed under the box: the card around the picker clips its corner
 * (chamfer), which would cut off anything that hangs out of it.
 */
const open = computed(() => focused.value && results.value.length > 0)
const listStyle = ref<Record<string, string>>({})
function place() {
  const r = input.value?.getBoundingClientRect()
  if (!r) return
  const below = innerHeight - r.bottom
  const up = below < 280 && r.top > below
  listStyle.value = {
    left: `${r.left}px`,
    width: `${r.width}px`,
    ...(up ? { bottom: `${innerHeight - r.top + 4}px` } : { top: `${r.bottom + 4}px` }),
  }
}
const onMove = () => open.value && place()
watch(open, async (o) => {
  if (!o) return
  await nextTick()
  place()
})
onMounted(() => {
  addEventListener('scroll', onMove, { passive: true, capture: true })
  addEventListener('resize', onMove, { passive: true })
})
onBeforeUnmount(() => {
  removeEventListener('scroll', onMove, { capture: true })
  removeEventListener('resize', onMove)
})

function pick(p: SearchPlayer) {
  emit('pick', p.id)
  query.value = ''
}
function onKey(e: KeyboardEvent) {
  if (e.key === 'Escape') {
    query.value = ''
    return
  }
  if (!results.value.length) return
  if (e.key === 'ArrowDown') active.value = (active.value + 1) % results.value.length
  else if (e.key === 'ArrowUp') active.value = (active.value - 1 + results.value.length) % results.value.length
  else if (e.key === 'Enter') pick(results.value[active.value]!)
  else return
  e.preventDefault()
}
</script>

<template>
  <div class="relative">
    <label :for="id" class="eyebrow text-muted">{{ label }}</label>
    <input
      :id="id"
      ref="input"
      v-model="query"
      type="search"
      autocomplete="off"
      role="combobox"
      :aria-expanded="open"
      :aria-controls="`${id}-list`"
      :aria-activedescendant="open ? `${id}-opt-${active}` : undefined"
      placeholder="Search by name or team"
      class="mt-1.5 h-11 w-full border border-line-strong bg-surface-2 px-3 text-sm text-text placeholder:text-faint transition-colors hover:border-muted focus:border-accent focus:outline-none focus-visible:outline-2 focus-visible:outline-offset-1"
      @input="active = 0"
      @keydown="onKey"
      @focus="focused = true"
      @blur="focused = false"
    />
    <Teleport to="body">
    <ul
      v-if="open"
      :id="`${id}-list`"
      role="listbox"
      :aria-label="`${label}: matching players`"
      class="chamfer chamfer-sm fixed z-50 border border-line-strong bg-surface-2 py-1.5 shadow-pop [--chamfer-line:var(--color-line-strong)]"
      :style="listStyle"
    >
      <li
        v-for="(p, i) in results"
        :id="`${id}-opt-${i}`"
        :key="p.id"
        role="option"
        :aria-selected="i === active"
        class="mx-1.5 flex cursor-pointer items-center gap-2.5 px-2 py-1.5 text-sm"
        :class="i === active ? 'bg-surface-3' : ''"
        @mousedown.prevent="pick(p)"
        @mouseenter="active = i"
      >
        <UiAvatar :src="p.avatarUrl" :name="p.name" size="xs" decorative />
        <span class="min-w-0 flex-1 truncate font-medium text-text">{{ p.name }}</span>
        <span v-if="p.team" class="shrink-0 text-xs text-muted">{{ p.team.tag }}</span>
      </li>
    </ul>
    </Teleport>
  </div>
</template>
