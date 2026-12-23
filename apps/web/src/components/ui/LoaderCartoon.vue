<script setup lang="ts">
import { computed } from 'vue'
import { usePreferredReducedMotion } from '@vueuse/core'
import emblem from '@/assets/brand/emblem-192.webp'
import { useLoaderClock } from '@/composables/useLoaderClock'
import { loadingLines } from '@/content/loading'
import { MAG, lineIndex, sceneAt, type LoaderSceneName } from '@/lib/loaderScene'
import { GRENADES, tankSceneAt } from '@/lib/tankScene'
import LoaderGunfight from './LoaderGunfight.vue'
import LoaderTank from './LoaderTank.vue'

/**
 * The loading animation (shown by UiLoader and AppSplash): a looping cartoon in front of the
 * (still) HSL emblem, with an ammo counter and a one-liner underneath. Each load picks one of two
 * scenes at random: the gunfight, or a grenade against a tank. Every loader shares one clock, so going from the page loader
 * to a panel's carries on mid-scene. In a page it waits a moment before fading in, so quick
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
    /** Always play this scene instead of a random one (/dev/ui). */
    only?: LoaderSceneName
  }>(),
  { size: 'page', label: 'Loading…', only: undefined },
)

/** For reduced motion: mid-spray, and the grenade in the air. */
const STILL_MS = { gunfight: 590, tank: 640 }
const still = usePreferredReducedMotion().value === 'reduce'
const { elapsed, seed, sceneName, handover } = useLoaderClock(!still)

const shown = computed(() => {
  const name = props.only ?? sceneName.value
  const at = still ? STILL_MS[name] : elapsed.value
  return name === 'tank' ? { name, frame: tankSceneAt(at), max: GRENADES } : { name, frame: sceneAt(at), max: MAG }
})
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
        <!-- Backdrop: a pale disc with the emblem, and a block skyline -->
        <circle cx="160" cy="88" r="84" class="fill-surface-2" />
        <image :href="emblem" x="122" y="18" width="76" height="76" opacity="0.28" />
        <path d="M22 165v-38h20v-16h22v30h18v-46h26v28h14v42zM198 165v-34h16v-22h24v-18h20v40h18v-14h20v48z" class="fill-surface-3" />
        <path d="M32 135h5v6h-5zM50 119h5v6h-5zM92 103h5v6h-5zM92 117h5v6h-5zM222 117h5v6h-5zM246 99h5v6h-5zM282 125h5v6h-5z" class="fill-line-strong" />

        <LoaderTank v-if="shown.name === 'tank'" :scene="shown.frame" />
        <LoaderGunfight v-else :scene="shown.frame" />
      </svg>

      <p v-if="!still" class="tnum leading-none" :class="size === 'panel' ? 'mt-2 text-base' : 'mt-4 text-3xl'">
        <span class="font-bold text-text">{{ String(shown.frame.ammo).padStart(2, '0') }}</span><span class="text-faint">/{{ String(shown.max).padStart(2, '0') }}</span>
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
