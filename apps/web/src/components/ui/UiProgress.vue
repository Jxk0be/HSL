<script setup lang="ts">
import { computed } from 'vue'

/** A thin labeled progress bar. `value` is 0 to 1; `text` is what screen readers hear ("31 / 40"). */
const props = defineProps<{ value: number; label: string; text?: string }>()
// Rounded down, so it only looks full when it is.
const percent = computed(() => Math.floor(Math.min(1, Math.max(0, props.value)) * 100))
</script>

<template>
  <span
    role="progressbar"
    :aria-label="label"
    aria-valuemin="0"
    aria-valuemax="100"
    :aria-valuenow="percent"
    :aria-valuetext="text"
    class="block h-1.5 w-full overflow-hidden bg-track"
  >
    <span class="block h-full bg-brand" :style="{ width: `${percent}%` }" />
  </span>
</template>
