<script setup lang="ts">
import { computed } from 'vue'
import { mapArt } from '@/lib/mapArt'

/**
 * A map's art behind a row, washed dark toward both ends so a name on the left and numbers on the
 * right stay readable. The row needs `relative isolate overflow-hidden`. `dim` grays it out.
 */
const props = defineProps<{ name: string; imageUrl?: string | null; dim?: boolean }>()
const src = computed(() => {
  const a = mapArt({ name: props.name, imageUrl: props.imageUrl })
  return a ? (a.srcSm ?? a.src) : null
})
</script>

<template>
  <span class="pointer-events-none absolute inset-0 -z-10 overflow-hidden" aria-hidden="true">
    <img
      v-if="src"
      :src="src"
      alt=""
      loading="lazy"
      decoding="async"
      class="size-full object-cover transition duration-500 group-hover/map:scale-105 motion-reduce:transition-none motion-reduce:group-hover/map:scale-100"
      :class="dim ? 'opacity-45 grayscale' : 'grayscale-[0.25]'"
    />
    <span v-else class="texture-crack absolute inset-0" />
    <span class="absolute inset-0 bg-gradient-to-r from-bg/90 via-bg/30 via-45% to-bg/90 to-75%" />
  </span>
</template>
