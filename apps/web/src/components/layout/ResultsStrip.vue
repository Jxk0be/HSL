<script setup lang="ts">
import ResultsTicker from './ResultsTicker.vue'
import { useRecentResults } from '@/composables/useRecentResults'

/** Thin strip under the header with the scrolling results ticker. Hidden while there are no results. */
const { results } = useRecentResults()
</script>

<template>
  <div v-if="results.length" class="h-9 border-b border-line bg-bg print:hidden">
    <div class="mx-auto flex h-full max-w-[90rem] items-center gap-3 pl-4 sm:pl-6">
      <span class="eyebrow hidden shrink-0 text-faint sm:block" aria-hidden="true">Results</span>
      <ResultsTicker />
    </div>
  </div>
</template>
