<script setup lang="ts">
import { computed } from 'vue'
import emblem from '@/assets/brand/emblem-192.webp'
import UiBadge from '@/components/ui/UiBadge.vue'
import { rarityLabel, type CallingCardRarity } from '@/config/callingCards'

/**
 * A calling card's rarity. Common and rare are plain badges; epic is a violet blade with a cut gem,
 * legendary is gold foil with the HSL face. The light that crosses them stops under reduced motion.
 */
const props = defineProps<{ rarity: CallingCardRarity }>()
const special = computed(() => props.rarity === 'epic' || props.rarity === 'legendary')
const mask = `url(${emblem}) center / contain no-repeat`
</script>

<template>
  <span v-if="special" class="rt" :class="`rt-${rarity}`">
    <span class="rt-face">
      <span v-if="rarity === 'legendary'" class="size-3.5 shrink-0 bg-on-accent" :style="{ mask, WebkitMask: mask }" aria-hidden="true" />
      <svg v-else viewBox="0 0 12 12" class="size-3 shrink-0" aria-hidden="true">
        <path d="M6 0 11 6 6 12 1 6Z" fill="#8b63f0" />
        <path d="M6 0 11 6H6Z" fill="#e9dcff" />
        <path d="M6 0 1 6h5Z" fill="#b796ff" />
        <path d="M6 12 11 6H6Z" fill="#6a41cf" />
      </svg>
      {{ rarityLabel[rarity] }}
    </span>
  </span>
  <UiBadge v-else :variant="rarity === 'rare' ? 'win' : 'neutral'">{{ rarityLabel[rarity] }}</UiBadge>
</template>

<style scoped>
/* The outer shape is the metal edge, the inner one the face; the glow follows the blade shape. */
.rt {
  --cut: 7px;
  --blade: polygon(var(--cut) 0, 100% 0, calc(100% - var(--cut)) 100%, 0 100%);
  position: relative;
  display: inline-flex;
  filter: drop-shadow(0 0 5px var(--glow));
}
.rt::before {
  content: '';
  position: absolute;
  inset: 0;
  clip-path: var(--blade);
  background: var(--edge);
}
.rt-face {
  position: relative;
  display: inline-flex;
  align-items: center;
  gap: 0.3rem;
  margin: 1px;
  padding: 0.125rem 0.8rem;
  overflow: hidden;
  clip-path: var(--blade);
  background: var(--face);
  color: var(--ink);
  font-family: var(--font-display);
  font-size: 0.8125rem;
  font-weight: 800;
  line-height: 1.125rem;
  letter-spacing: 0.1em;
  text-transform: uppercase;
  white-space: nowrap;
}
.rt-face::after {
  content: '';
  position: absolute;
  inset: 0;
  background: linear-gradient(105deg, transparent 38%, var(--shine) 50%, transparent 62%);
  transform: translateX(-110%);
  animation: rt-shine var(--pace) ease-in-out infinite;
  pointer-events: none;
}
.rt-legendary {
  --glow: rgb(213 169 69 / 0.55);
  --edge: linear-gradient(180deg, #fff3c9, #a8761c 60%, #ffe08a);
  --face: linear-gradient(100deg, #c08a27, #f3cf72 28%, #fff0bd 46%, #e2b24a 64%, #b98223);
  --ink: var(--color-on-accent);
  --shine: rgb(255 255 255 / 0.85);
  --pace: 3.6s;
}
.rt-epic {
  --glow: rgb(139 99 240 / 0.5);
  --edge: linear-gradient(100deg, #d9c5ff, #7a4fe0 45%, #c3a4ff);
  --face: linear-gradient(100deg, #1d1236, #3d2279 55%, #24154a);
  --ink: #e6d9ff;
  --shine: rgb(201 172 255 / 0.4);
  --pace: 5.2s;
}
@keyframes rt-shine {
  0%,
  45% {
    transform: translateX(-110%);
  }
  100% {
    transform: translateX(110%);
  }
}
@media (prefers-reduced-motion: reduce) {
  .rt-face::after {
    animation: none;
  }
}
</style>
