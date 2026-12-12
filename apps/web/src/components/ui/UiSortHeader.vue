<script setup lang="ts">
import { computed } from 'vue'
import { ariaSort, nextSort, type SortState } from '@/lib/tableSort'

/**
 * A sortable <th> for hand-built tables: the label is a button that sorts by `col` (numbers high
 * first, text A to Z, a second click flips). Classes on the component go on the <th>.
 */
const props = defineProps<{ col: string; label: string; numeric?: boolean; title?: string }>()
const sort = defineModel<SortState | null | undefined>('sort', { required: true })

const active = computed(() => sort.value?.key === props.col)
const dir = computed(() => (active.value ? sort.value!.dir : null))
</script>

<template>
  <th scope="col" :aria-sort="ariaSort(sort, col)" :title="title">
    <button
      type="button"
      class="inline-flex items-center gap-1 tracking-[inherit] [text-transform:inherit] hover:text-text focus-visible:outline-2 focus-visible:outline-accent"
      :class="[numeric ? 'flex-row-reverse' : '', active ? 'text-text' : '']"
      @click="sort = nextSort(sort, col, !!numeric)"
    >
      {{ label }}
      <svg viewBox="0 0 10 10" class="size-2.5 shrink-0" aria-hidden="true">
        <path v-if="dir !== 'desc'" d="M5 2l3 3H2z" fill="currentColor" :opacity="active ? 1 : 0.4" />
        <path v-if="dir !== 'asc'" d="M5 8L2 5h6z" fill="currentColor" :opacity="active ? 1 : 0.4" />
      </svg>
    </button>
  </th>
</template>
