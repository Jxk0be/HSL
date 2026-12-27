<script setup lang="ts">
defineProps<{ pages: number; total: number; label: string }>()
const page = defineModel<number>({ required: true })
</script>

<template>
  <nav v-if="pages > 1" :aria-label="label" class="flex items-center justify-between gap-2 text-sm sm:gap-4">
    <button
      type="button"
      class="chamfer chamfer-sm ring-focus relative shrink-0 border border-line-strong px-3 sm:px-3.5 py-2 font-heading tracking-[0.08em] uppercase hover:border-muted disabled:opacity-40 [--chamfer-line:var(--color-line-strong)]"
      :disabled="page === 0"
      @click="page--"
    >
      ← Previous
    </button>
    <p class="tnum text-muted" aria-live="polite">Page {{ page + 1 }} of {{ pages }}<span class="hidden sm:inline"> · {{ total }} total</span></p>
    <button
      type="button"
      class="chamfer chamfer-sm ring-focus relative shrink-0 border border-line-strong px-3 sm:px-3.5 py-2 font-heading tracking-[0.08em] uppercase hover:border-muted disabled:opacity-40 [--chamfer-line:var(--color-line-strong)]"
      :disabled="page >= pages - 1"
      @click="page++"
    >
      Next →
    </button>
  </nav>
</template>
