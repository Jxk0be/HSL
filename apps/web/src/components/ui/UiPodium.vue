<script setup lang="ts" generic="T extends { key: string }">
/**
 * The top three, best first: #2 · #1 · #3 from sm up, with #1 taller; on phones #1 across the top
 * and the other two side by side. The slot draws each card's content.
 */
defineProps<{ entries: readonly T[]; label: string }>()
const place = (rank: number) =>
  rank === 1
    ? 'col-span-2 border-text [--chamfer-line:var(--color-text)] sm:order-2 sm:col-span-1'
    : `border-line hover:border-muted hover:[--chamfer-line:var(--color-muted)] sm:mt-6 ${rank === 2 ? 'sm:order-1' : 'sm:order-3'}`
</script>

<template>
  <ol :aria-label="label" class="grid grid-cols-2 gap-3 sm:grid-cols-3">
    <li
      v-for="(entry, i) in entries.slice(0, 3)"
      :key="entry.key"
      class="chamfer @container relative isolate min-w-0 overflow-hidden border bg-surface"
      :class="place(i + 1)"
    >
      <slot :entry="entry" :rank="i + 1" />
    </li>
  </ol>
</template>
