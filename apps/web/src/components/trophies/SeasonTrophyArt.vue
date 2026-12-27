<script setup lang="ts">
import { computed, ref } from 'vue'
import avif from '@/assets/trophies/season-champion.avif'
import webp from '@/assets/trophies/season-champion.webp'
import still from '@/assets/trophies/season-champion-still.webp'

/**
 * The season trophy: a rendered 3D loop (it turns, the cup burns) with the season's name on its plate.
 * The still is the loop's first frame: it shows until the loop has loaded, and stays under reduced motion.
 * Decorative: the title is always written next to it. The width comes from the parent.
 */
const props = defineProps<{ plate: string }>()
/** "HSL: Season 2" is too long for the plate. */
const text = computed(() => props.plate.replace(/^HSL:\s*/i, ''))
const playing = ref(false)
</script>

<template>
  <span class="@container relative block aspect-[6/7]" aria-hidden="true">
    <span class="trophy-glow absolute -inset-x-1/4 -top-[5%] bottom-[5%]" />
    <img :src="still" alt="" width="480" height="560" decoding="async" class="absolute inset-0 size-full" :class="playing ? 'opacity-0' : ''" />
    <picture>
      <source media="(prefers-reduced-motion: reduce)" :srcset="still" type="image/webp" />
      <source :srcset="avif" type="image/avif" />
      <img :src="webp" alt="" width="480" height="560" decoding="async" class="absolute inset-0 size-full" @load="playing = true" />
    </picture>
    <span class="absolute top-[89.9%] left-[31.3%] grid h-[7.4%] w-[37.4%] place-items-center overflow-hidden">
      <span class="trophy-plate truncate font-heading leading-none">{{ text }}</span>
    </span>
  </span>
</template>

<style scoped>
.trophy-glow {
  background: radial-gradient(closest-side, rgb(213 169 69 / 0.3), rgb(196 92 24 / 0.12) 55%, transparent);
  animation: trophy-breathe 4.8s ease-in-out infinite alternate;
}
.trophy-plate {
  font-size: 7cqw;
  letter-spacing: 0.06em;
  color: transparent;
  background: linear-gradient(#ffe9ae, #d5a945 60%, #9a6f22);
  background-clip: text;
}
@keyframes trophy-breathe {
  from {
    opacity: 0.65;
  }
}
@media (prefers-reduced-motion: reduce) {
  .trophy-glow {
    animation: none;
  }
}
</style>
