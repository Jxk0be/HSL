<script setup lang="ts">
import { computed } from 'vue'
import { scene, type SceneName } from './scenes'

/**
 * Soldiers on the right of a header or panel, fading into the ground on the left where the words are; on phones
 * and tablets they stand above the words (leave `pt-36 sm:pt-48` for them, `pt-26 sm:pt-32` when `compact`). The parent needs `relative isolate
 * overflow-hidden`; beside the words the picture is always as tall as it, so nobody loses their head. A background image on purpose: browsers without AVIF just show the plain ground.
 */
const props = defineProps<{
  name: SceneName
  /** In a box narrower than the page: further to the right, clear of the words. Not on phones. */
  panel?: boolean
  /** A lower band on phones and tablets, for pages people open for the table under it. */
  compact?: boolean
}>()
const art = computed(() => scene(props.name))
</script>

<template>
  <div class="pointer-events-none absolute inset-0 -z-10" aria-hidden="true">
    <div class="relative mx-auto h-full max-w-7xl">
      <div class="scene absolute" :class="{ panel, compact }" :style="{ backgroundImage: `url(${art.src})`, '--ratio': art.ratio }" />
    </div>
  </div>
</template>

<style scoped>
/* Phones and tablets: a band along the top with every face in it, and the words under it. */
.scene {
  top: 0;
  right: 0;
  width: 100%;
  height: 11rem;
  background-size: cover;
  background-position: right 25%;
  mask-image: linear-gradient(to bottom, #000 55%, transparent);
}
.compact {
  height: 8rem;
}
.panel {
  display: none;
}
@media (min-width: 40rem) {
  .scene {
    height: 15rem;
  }
  .compact {
    height: 10.5rem;
  }
  .panel {
    display: block;
    right: -10rem;
    width: auto;
    height: 100%;
    aspect-ratio: var(--ratio);
    mask-image: linear-gradient(to right, transparent, #000 40%);
  }
}
/* From here the picture stands beside the words. Small laptops: a longer fade, since they come closer. */
@media (min-width: 64rem) {
  .scene {
    width: auto;
    height: 100%;
    aspect-ratio: var(--ratio);
  }
  .scene:not(.panel) {
    right: -2rem;
    mask-image: linear-gradient(to right, transparent 22%, #000 62%);
  }
}
@media (min-width: 80rem) {
  .panel {
    right: -7rem;
  }
  .scene:not(.panel) {
    right: 0;
    mask-image: linear-gradient(to right, transparent, #000 40%);
  }
}
/* Screens wider than the page: fade out on the right too, so the picture has no hard edge. */
@media (min-width: 82rem) {
  .scene:not(.panel) {
    mask-image: linear-gradient(to right, transparent, #000 40%, #000 88%, transparent);
  }
}
</style>
