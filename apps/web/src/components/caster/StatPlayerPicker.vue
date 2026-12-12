<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, ref, useId, watch } from 'vue'
import { isNewPlayer, newPlayer } from '@/lib/casterStats'
import { searchStatPlayers, type StatPlayerOption } from '@/composables/useCaster'

/**
 * Searchable player picker for the stat editor (ARIA combobox). Shows this side's roster first;
 * typing 2+ letters also searches every registered player and Discord server member. Someone who is
 * in neither can be added by the name typed: Staff link their account when they join.
 */
const props = defineProps<{
  matchId: string
  /** This side's roster (shown first). */
  roster: StatPlayerOption[]
  /** Keys already used on this map (shown, but can't be picked twice). */
  taken: Set<string>
  label: string
  cell: string
}>()
const model = defineModel<{ key: string; name: string }>({ required: true })
const emit = defineEmits<{ picked: []; enter: [shift: boolean]; arrow: [dir: 'up' | 'down' | 'right'] }>()

const listId = useId()
const query = ref('')
const open = ref(false)
const active = ref(0)
const remote = ref<StatPlayerOption[]>([])
const searching = ref(false)
/** The text the remote results are for: "add by name" waits for it, so Enter never adds someone who exists. */
const searched = ref('')

const options = computed(() => {
  const q = query.value.trim().toLowerCase()
  const local = props.roster.filter((o) => !q || o.name.toLowerCase().includes(q))
  const extra = remote.value.filter((o) => !local.some((l) => l.key === o.key))
  const list = [...local, ...extra].slice(0, 40)
  const typed = searched.value === query.value.trim() ? newPlayer(query.value) : null
  if (typed) list.push({ ...typed, userId: null, teamId: null, sub: false, emergencySub: false, registered: false, inServer: false, banned: false })
  return list
})

let timer: ReturnType<typeof setTimeout> | undefined
watch(query, (q) => {
  clearTimeout(timer)
  if (q.trim().length < 2) {
    remote.value = []
    searched.value = ''
    return
  }
  timer = setTimeout(async () => {
    searching.value = true
    const found = await searchStatPlayers(props.matchId, q.trim())
    if (query.value !== q) return // typed on meanwhile: a newer search is coming
    remote.value = found
    searched.value = q.trim()
    searching.value = false
  }, 250)
})
onBeforeUnmount(() => clearTimeout(timer))

// The list is teleported to <body>: the stat card's chamfer (clip-path) would cut it off.
const input = ref<HTMLInputElement | null>(null)
const pos = ref<Record<string, string>>({})
const LIST_MAX = 256 // max-h-64

function place() {
  const el = input.value
  if (!el) return
  const r = el.getBoundingClientRect()
  const below = window.innerHeight - r.bottom
  const up = below < LIST_MAX + 8 && r.top > below
  pos.value = {
    left: `${r.left}px`,
    width: `${r.width}px`,
    ...(up ? { bottom: `${window.innerHeight - r.top + 4}px` } : { top: `${r.bottom + 4}px` }),
  }
}

watch(open, async (o) => {
  if (o) {
    await nextTick()
    place()
    window.addEventListener('scroll', place, true)
    window.addEventListener('resize', place)
  } else {
    window.removeEventListener('scroll', place, true)
    window.removeEventListener('resize', place)
  }
})
onBeforeUnmount(() => {
  window.removeEventListener('scroll', place, true)
  window.removeEventListener('resize', place)
})

const disabled = (o: StatPlayerOption) => props.taken.has(o.key) && o.key !== model.value.key

function show() {
  query.value = ''
  active.value = 0
  open.value = true
}

function choose(o: StatPlayerOption | undefined) {
  if (!o || disabled(o)) return
  model.value = { key: o.key, name: o.name }
  open.value = false
  emit('picked')
}

function clear() {
  model.value = { key: '', name: '' }
  query.value = ''
}

function onKeydown(e: KeyboardEvent) {
  switch (e.key) {
    case 'ArrowDown':
      e.preventDefault()
      if (!open.value) show()
      else active.value = Math.min(options.value.length - 1, active.value + 1)
      break
    case 'ArrowUp':
      e.preventDefault()
      if (open.value) active.value = Math.max(0, active.value - 1)
      else emit('arrow', 'up')
      break
    case 'Enter':
      e.preventDefault()
      if (open.value && options.value.length) choose(options.value[active.value])
      else emit('enter', e.shiftKey)
      break
    case 'Escape':
      if (open.value) {
        e.preventDefault()
        open.value = false
      }
      break
    case 'Tab':
      open.value = false
      break
  }
}

const tag = (o: StatPlayerOption) =>
  [o.unlinked ? (o.hint ? `no account · ${o.hint}` : 'no account') : null, o.emergencySub ? 'emergency sub' : o.sub ? 'sub' : null, !o.registered && !o.unlinked ? 'not signed up' : null, o.registered && !o.inServer ? 'not in Discord' : null, o.banned ? 'banned' : null]
    .filter(Boolean)
    .join(' · ')
</script>

<template>
  <div class="relative min-w-0">
    <div class="flex items-center">
      <input
        ref="input"
        :value="open ? query : model.name"
        :data-cell="cell"
        role="combobox"
        :aria-label="label"
        :aria-expanded="open"
        :aria-controls="listId"
        :aria-activedescendant="open && options.length ? `${listId}-${active}` : undefined"
        aria-autocomplete="list"
        autocomplete="off"
        :placeholder="model.key ? '' : 'Player…'"
        class="h-9 w-full min-w-0 border border-line-strong bg-surface-2 px-2 pr-7 text-sm focus-visible:border-accent focus-visible:outline-2 focus-visible:outline-accent"
        @focus="show"
        @blur="open = false"
        @input="((query = ($event.target as HTMLInputElement).value), (open = true), (active = 0))"
        @keydown="onKeydown"
      />
      <button
        v-if="model.key && !open"
        type="button"
        class="-ml-7 flex size-7 items-center justify-center text-muted hover:text-text focus-visible:outline-2 focus-visible:outline-accent"
        :aria-label="`Clear ${label}`"
        @click="clear"
      >
        ×
      </button>
    </div>
    <Teleport to="body">
    <ul
      v-if="open"
      :id="listId"
      role="listbox"
      :aria-label="label"
      :style="pos"
      class="fixed z-50 max-h-64 w-full min-w-56 overflow-y-auto border border-line-strong bg-surface-3 py-1 text-sm shadow-lg"
    >
      <li v-if="!options.length" class="px-3 py-2 text-muted">{{ searching ? 'Searching…' : query.trim().length < 2 ? 'Type 2+ letters to search everyone' : 'No one found' }}</li>
      <li
        v-for="(o, i) in options"
        :id="`${listId}-${i}`"
        :key="o.key"
        role="option"
        :aria-selected="i === active"
        :aria-disabled="disabled(o) || undefined"
        class="flex cursor-pointer items-baseline justify-between gap-2 px-3 py-1.5"
        :class="[i === active ? 'bg-surface-2' : '', disabled(o) ? 'cursor-not-allowed text-faint' : '', isNewPlayer(o.key) && i > 0 ? 'border-t border-line' : '']"
        @mousedown.prevent="choose(o)"
        @mouseenter="active = i"
      >
        <template v-if="isNewPlayer(o.key)">
          <span class="min-w-0 truncate">Add “{{ o.name }}”</span>
          <span class="shrink-0 text-xs text-muted">{{ disabled(o) ? 'already listed' : 'not on the site' }}</span>
        </template>
        <template v-else>
          <span class="truncate">{{ o.name }}</span>
          <span class="shrink-0 text-xs text-muted">{{ disabled(o) ? 'already listed' : tag(o) }}</span>
        </template>
      </li>
    </ul>
    </Teleport>
  </div>
</template>
