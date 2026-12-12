<script setup lang="ts">
import { computed, useId } from 'vue'
import { achievementIcon } from '@/config/achievementIcons'
import type { Rarity } from '@/lib/achievements'
import { MEDAL_SHAPE, MEDAL_SIZE, rimFacets } from '@/lib/medal'

/**
 * A struck stone medal. The frame tells the rarity without color: a plain ring, a notched ring, a
 * notched ring with blades, and the same with a crown and a thin gold edge. An uploaded image
 * replaces the whole medal. Decorative: the name is always written next to it.
 */
const props = withDefaults(
  defineProps<{ rarity: Rarity; icon: string; imageUrl?: string | null; locked?: boolean; size?: number }>(),
  { size: 72, imageUrl: null },
)

const uid = useId()
const shape = computed(() => MEDAL_SHAPE[props.rarity])
const rim = computed(() => rimFacets(props.rarity))
const iconSize = computed(() => rim.value.face * 1.24)
const iconAt = computed(() => ({ x: 60 - iconSize.value / 2, y: shape.value.cy - iconSize.value / 2 }))
const mark = computed(() => achievementIcon(props.icon))
// The cracks turn with the icon, so medals side by side don't share one pattern.
const crackTurn = computed(() => [...props.icon].reduce((n, c) => n + c.charCodeAt(0) * 37, 0) % 360)

// One side's blades, each as its lit and shaded half; the other side is the mirror image.
const BLADES = [
  { lit: 'M84 36 Q101 31 115 8 L92 45 Z', shade: 'M115 8 Q115 37 96 52 L92 45 Z' },
  { lit: 'M95 52 Q109 53 119 45 L99 62 Z', shade: 'M119 45 Q117 64 98 70 L99 62 Z' },
  { lit: 'M97 71 Q107 79 106 98 L91 83 Z', shade: 'M106 98 Q91 98 80 91 L91 83 Z' },
]
</script>

<template>
  <span class="relative inline-block shrink-0" :class="locked ? 'medal-locked' : ''" :style="{ width: `${size}px`, height: `${size}px` }" aria-hidden="true">
    <img v-if="imageUrl" :src="imageUrl" alt="" loading="lazy" decoding="async" class="size-full object-contain" />
    <svg v-else :viewBox="`0 0 ${MEDAL_SIZE} ${MEDAL_SIZE}`" class="size-full overflow-visible" focusable="false">
      <defs>
        <linearGradient :id="`${uid}-lit`" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stop-color="#f3eee4" />
          <stop offset="1" stop-color="#a29d95" />
        </linearGradient>
        <linearGradient :id="`${uid}-shade`" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stop-color="#8d877c" />
          <stop offset="1" stop-color="#423d36" />
        </linearGradient>
        <radialGradient :id="`${uid}-face`" cx="0.36" cy="0.28" r="0.85">
          <stop offset="0" stop-color="#3b3833" />
          <stop offset="0.55" stop-color="#201f1e" />
          <stop offset="1" stop-color="#0d0d0e" />
        </radialGradient>
      </defs>

      <template v-if="rarity === 'epic' || rarity === 'legendary'">
        <g v-for="side in [1, -1]" :key="side" :transform="`translate(${side === 1 ? 0 : 120} ${shape.cy - 60}) scale(${side} 1)`">
          <template v-for="(b, i) in BLADES" :key="i">
            <path :d="b.lit" :fill="`url(#${uid}-lit)`" />
            <path :d="b.shade" :fill="`url(#${uid}-shade)`" />
          </template>
        </g>
      </template>

      <polygon v-for="(f, i) in rim.facets" :key="i" :points="f.points" :fill="f.fill" :stroke="f.fill" stroke-width="0.4" />
      <circle cx="60" :cy="shape.cy" :r="rim.face" :fill="`url(#${uid}-face)`" stroke="#0a0a0b" stroke-width="1" />
      <circle v-if="rarity === 'legendary'" cx="60" :cy="shape.cy" :r="rim.face + 1.4" fill="none" stroke="var(--color-accent)" stroke-width="1.6" />

      <!-- Cracks across the face: a dark cut over its lit lower lip. -->
      <g :transform="`translate(60 ${shape.cy}) rotate(${crackTurn}) scale(${rim.face / 36})`" fill="none" stroke-linejoin="bevel">
        <g
          v-for="lip in [true, false]"
          :key="String(lip)"
          :transform="lip ? 'translate(0.7 0.8)' : undefined"
          :stroke="lip ? '#ece7de' : '#050506'"
          :stroke-opacity="lip ? 0.16 : 0.9"
          :stroke-width="lip ? 0.7 : 1"
        >
          <path d="M-35 -6 L-25 -9 L-19 -3 L-10 -7 M-25 -9 L-22 -18 L-27 -23" />
          <path d="M34 11 L25 8 L19 15 L10 13 M19 15 L21 24 L15 31" />
          <path d="M6 -35 L9 -27 L4 -21" />
        </g>
      </g>

      <template v-if="rarity === 'legendary'">
        <path d="M43 33 L38 10 L50 20 L60 3 L70 20 L82 10 L77 33 Q60 26 43 33 Z" :fill="`url(#${uid}-lit)`" stroke="var(--color-accent)" stroke-width="1.4" stroke-linejoin="round" />
        <path d="M60 3 L70 20 L82 10 L77 33 Q69 29.6 60 29.5 Z" fill="#423d36" fill-opacity="0.42" />
        <path d="M60 16 L63.4 21 L60 26 L56.6 21 Z" fill="var(--color-accent)" />
      </template>

      <!-- The mark: a dark cut behind it, then bone, so it reads as raised. -->
      <component :is="mark" :x="iconAt.x + 1.3" :y="iconAt.y + 1.6" :size="iconSize" color="#000" :stroke-width="2.6" />
      <component :is="mark" :x="iconAt.x" :y="iconAt.y" :size="iconSize" color="#ece7de" fill="#ece7de" fill-opacity="0.2" :stroke-width="2" />
    </svg>
  </span>
</template>

<style scoped>
.medal-locked {
  filter: grayscale(1) brightness(0.5);
}
</style>
