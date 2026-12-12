<script setup lang="ts">
import { computed, useId } from 'vue'
import { usePreferredReducedMotion } from '@vueuse/core'
import emblem from '@/assets/brand/emblem-192.webp'
import { useLoaderClock } from '@/composables/useLoaderClock'
import { loadingLines } from '@/content/loading'
import { GROUND, HERO_X, MAG, RIVAL_X, lineIndex, sceneAt } from '@/lib/loaderScene'
import LoaderSoldier from './LoaderSoldier.vue'

/**
 * The loading animation (shown by UiLoader and AppSplash): a looping cartoon gunfight in front of the (still) HSL emblem, with an ammo
 * counter and a one-liner underneath. Every loader shares one clock, so going from the page loader
 * to a panel's carries on mid-fight. In a page it waits a moment before fading in, so quick
 * loads don't flash it. Reduced motion gets one still frame and the plain label.
 *  - screen: the whole window (AppSplash)
 *  - page:   the body of a page
 *  - panel:  a card, tab or modal section
 */
const props = withDefaults(
  defineProps<{
    size?: 'screen' | 'page' | 'panel'
    /** Screen reader text (also shown under reduced motion). */
    label?: string
  }>(),
  { size: 'page', label: 'Loading…' },
)

/** Mid-spray, for reduced motion. */
const STILL_MS = 590
const clipId = useId()
const still = usePreferredReducedMotion().value === 'reduce'
const { elapsed, seed, handover } = useLoaderClock(!still)

const scene = computed(() => sceneAt(still ? STILL_MS : elapsed.value))
const line = computed(() => (still ? props.label : loadingLines[lineIndex(elapsed.value, seed.value, loadingLines.length)]))

// Fixed pseudo-random ash, every third flake a gold ember.
const ash = Array.from({ length: 14 }, (_, i) => {
  const r = (n: number) => (((Math.sin(i * 12.9898 + n * 78.233) * 43758.5453) % 1) + 1) % 1
  return {
    left: `${(r(1) * 100).toFixed(1)}%`,
    '--size': `${(1.5 + r(2) * 2).toFixed(1)}px`,
    '--dur': `${(3.5 + r(3) * 4).toFixed(1)}s`,
    '--delay': `${(-r(4) * 7).toFixed(1)}s`,
    '--drift': `${((r(5) - 0.5) * 60).toFixed(0)}px`,
  }
})
</script>

<template>
  <div
    class="loader relative isolate grid w-full justify-items-center overflow-hidden px-4"
    :class="[
      size === 'screen' ? 'min-h-dvh items-center' : size === 'page' ? 'min-h-[max(24rem,62dvh)] items-start pt-8 pb-10 sm:items-center sm:pt-10' : 'min-h-56 items-center py-6',
      { 'loader-wait': !handover && size !== 'screen' },
    ]"
    role="status"
    aria-busy="true"
  >
    <span class="sr-only">{{ label }}</span>

    <div v-if="size !== 'panel'" class="loader-stage absolute inset-0 -z-10" aria-hidden="true">
      <div class="texture-crack absolute inset-0" />
      <template v-if="!still">
        <span v-for="(a, i) in ash" :key="i" class="loader-ash absolute" :class="i % 3 === 0 ? 'bg-accent' : 'bg-text'" :style="a" />
      </template>
    </div>

    <div class="flex w-full flex-col items-center" aria-hidden="true">
      <svg viewBox="0 0 320 190" class="h-auto max-w-full overflow-visible" :class="size === 'panel' ? 'w-56' : 'w-80 sm:w-[30rem]'" fill="none">
        <clipPath :id="clipId"><rect x="-40" y="-60" width="400" :height="GROUND + 60" /></clipPath>

        <!-- Backdrop: a pale disc with the emblem, and a block skyline -->
        <circle cx="160" cy="88" r="84" class="fill-surface-2" />
        <image :href="emblem" x="122" y="18" width="76" height="76" opacity="0.28" />
        <path d="M22 165v-38h20v-16h22v30h18v-46h26v28h14v42zM198 165v-34h16v-22h24v-18h20v40h18v-14h20v48z" class="fill-surface-3" />
        <path d="M32 135h5v6h-5zM50 119h5v6h-5zM92 103h5v6h-5zM92 117h5v6h-5zM222 117h5v6h-5zM246 99h5v6h-5zM282 125h5v6h-5z" class="fill-line-strong" />

        <g :clip-path="`url(#${clipId})`">
          <g :transform="`translate(${HERO_X} ${GROUND})`"><LoaderSoldier :pose="scene.hero" /></g>
          <g :transform="`translate(${RIVAL_X} ${GROUND}) scale(-1 1)`"><LoaderSoldier :pose="scene.rival" rival :alarmed="scene.alarm" /></g>
        </g>

        <!-- Cover: sandbags for us, a crate for him -->
        <g class="fill-muted stroke-bg" stroke-width="2.5">
          <rect x="42" y="148" width="24" height="17" rx="7" /><rect x="64" y="148" width="24" height="17" rx="7" /><rect x="86" y="148" width="24" height="17" rx="7" />
          <rect x="52" y="133" width="24" height="17" rx="7" /><rect x="74" y="133" width="24" height="17" rx="7" />
        </g>
        <g class="stroke-bg" stroke-width="2.5" stroke-linejoin="round">
          <path d="M218 131h62v34h-62z" class="fill-accent-dim" />
          <path d="M224 137h50v22h-50zM224 159l50-22" />
        </g>
        <path d="M14 165h292" class="stroke-line-strong" stroke-width="2" stroke-linecap="round" />

        <!-- Rounds and shell casings -->
        <path
          v-for="(b, i) in scene.tracers"
          :key="`b${i}`"
          d="M-9 0h18"
          :transform="`translate(${b.x.toFixed(1)} ${b.y.toFixed(1)}) rotate(${b.angle})`"
          :class="b.ours ? 'stroke-accent-strong' : 'stroke-text'"
          stroke-width="2.5"
          stroke-linecap="round"
        />
        <rect
          v-for="(c, i) in scene.shells"
          :key="`c${i}`"
          x="-3"
          y="-1.3"
          width="6"
          height="2.6"
          rx="0.8"
          class="fill-accent"
          :transform="`translate(${c.x.toFixed(1)} ${c.y.toFixed(1)}) rotate(${c.spin.toFixed(0)})`"
        />

        <path v-if="scene.alarm" d="M247 48h7l-2 16h-3zM248 67h5v5h-5z" class="fill-text" />
        <path
          v-if="scene.hit !== null"
          d="M-15-15l9 9M15-15l-9 9M-15 15l9-9M15 15l-9-9"
          class="stroke-text"
          stroke-width="3"
          stroke-linecap="round"
          :transform="`translate(${RIVAL_X} 106) scale(${(1.35 - scene.hit * 0.45).toFixed(2)})`"
        />
        <text
          v-if="scene.score !== null"
          :x="RIVAL_X - 25"
          :y="66 - scene.score * 22"
          :opacity="Math.min(1, (1 - scene.score) * 2.5)"
          text-anchor="middle"
          class="fill-accent font-heading text-2xl"
        >
          +100
        </text>
      </svg>

      <p v-if="!still" class="tnum leading-none" :class="size === 'panel' ? 'mt-2 text-base' : 'mt-4 text-3xl'">
        <span class="font-bold text-text">{{ String(scene.ammo).padStart(2, '0') }}</span><span class="text-faint">/{{ MAG }}</span>
      </p>
      <Transition name="loader-line" mode="out-in">
        <p :key="line" class="mt-3 text-center text-muted" :class="size === 'panel' ? 'text-sm' : 'font-heading text-xl sm:text-2xl'">{{ line }}</p>
      </Transition>
    </div>
  </div>
</template>

<style scoped>
/* Quick loads finish before this fades in, so they never flash a loader. */
.loader-wait {
  animation: loader-in 220ms ease-out 140ms both;
}
@keyframes loader-in {
  from {
    opacity: 0;
  }
}

.loader-stage {
  mask-image: radial-gradient(ellipse 60% 60% at center, black 20%, transparent 100%);
}

.loader-ash {
  bottom: 10%;
  width: var(--size);
  height: var(--size);
  border-radius: 9999px;
  opacity: 0;
  animation: loader-ash var(--dur) linear var(--delay) infinite;
}
@keyframes loader-ash {
  15% {
    opacity: 0.7;
  }
  100% {
    opacity: 0;
    transform: translate3d(var(--drift), -22rem, 0);
  }
}

.loader-line-enter-active,
.loader-line-leave-active {
  transition:
    opacity 140ms ease-out,
    transform 140ms ease-out;
}
.loader-line-enter-from {
  opacity: 0;
  transform: translateY(6px);
}
.loader-line-leave-to {
  opacity: 0;
  transform: translateY(-6px);
}
</style>
