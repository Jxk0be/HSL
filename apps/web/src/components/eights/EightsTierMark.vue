<script setup lang="ts">
import { computed } from 'vue'
import emblem from '@/assets/brand/emblem-192.webp'
import type { Tier } from '@/lib/eightsTiers'

/**
 * A tier as the HSL emblem filled with the tier's shade (Iridescent shimmers), plus the name in the
 * tier's color unless `bare`. Null = no confirmed game yet: a gray emblem, "Unranked".
 */
const props = withDefaults(defineProps<{ tier: Tier | null; bare?: boolean; size?: number }>(), { size: 18 })

const top = computed(() => props.tier?.id === 'iridescent')
const label = computed(() => props.tier?.name ?? 'Unranked')
const mask = `url(${emblem}) center / contain no-repeat`
const emblemStyle = computed(() => ({
  width: `${props.size}px`,
  height: `${props.size}px`,
  mask,
  WebkitMask: mask,
  background: props.tier?.fill ?? 'var(--color-line-strong)',
  backgroundSize: top.value ? '200% 200%' : undefined,
}))
const nameStyle = computed(() =>
  top.value
    ? { background: props.tier!.fill, backgroundSize: '200% 200%', WebkitBackgroundClip: 'text', backgroundClip: 'text', color: 'transparent' }
    : { color: props.tier?.color },
)
</script>

<template>
  <span class="inline-flex items-center gap-1.5 align-middle" :title="bare ? label : undefined">
    <span class="shrink-0" :class="top ? 'tier-shimmer' : ''" :style="emblemStyle" aria-hidden="true" />
    <span v-if="!bare" class="eyebrow" :class="[tier ? '' : 'text-faint', top ? 'tier-shimmer' : '']" :style="nameStyle">{{ label }}</span>
    <span v-else class="sr-only">{{ label }}</span>
  </span>
</template>

<style scoped>
.tier-shimmer {
  animation: tier-shimmer 6s ease-in-out infinite alternate;
}
@keyframes tier-shimmer {
  from {
    background-position: 0% 50%;
  }
  to {
    background-position: 100% 50%;
  }
}
@media (prefers-reduced-motion: reduce) {
  .tier-shimmer {
    animation: none;
  }
}
</style>
