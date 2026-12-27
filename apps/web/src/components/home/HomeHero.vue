<script setup lang="ts">
import HeroBackdrop from './HeroBackdrop.vue'
import HeroFace from './HeroFace.vue'
import UiCountdown from '@/components/ui/UiCountdown.vue'
import { homeContent as c } from '@/content/home'
import type { Milestone } from '@/lib/seasonPhase'

/** Top of the home page, for visitors and members: the stone face with the headline set across it. */
defineProps<{
  /** "HSL: Season 2, signups open" */
  status: string
  next: Milestone | null
}>()
</script>

<template>
  <section class="hero relative isolate flex flex-col overflow-hidden bg-bg" aria-labelledby="home-title">
    <HeroBackdrop class="-z-20" />
    <HeroFace class="hero-face absolute! -z-10" />
    <!-- The stone sinks into the dark behind the headline. -->
    <div class="absolute inset-x-0 bottom-0 -z-10 h-3/5 bg-gradient-to-t from-bg from-35% sm:from-30% via-bg/70 to-transparent" aria-hidden="true" />

    <div class="mx-auto flex w-full max-w-7xl flex-1 flex-col px-4 pt-6 pb-10 sm:px-6 sm:pt-10 sm:pb-12">
      <div class="rise">
        <p class="font-heading text-2xl sm:text-3xl">{{ status }}</p>
        <p v-if="next" class="mt-1 flex flex-wrap items-baseline gap-x-3 text-sm text-muted">
          {{ next.label }} in <UiCountdown :to="next.at.toISOString()" size="md" />
        </p>
      </div>

      <h1 id="home-title" class="hero-title rise mt-auto" style="--rise-delay: 120ms">
        <span class="block">{{ c.headline[0] }}</span>
        <span class="block">{{ c.headline[1] }}</span>
      </h1>
      <div class="rise mt-6 flex flex-col gap-6 lg:flex-row lg:items-center lg:justify-between" style="--rise-delay: 240ms">
        <p class="max-w-lg text-base text-muted sm:text-lg">{{ c.intro }}</p>
        <div class="flex shrink-0 flex-wrap gap-2 sm:gap-3"><slot name="actions" /></div>
      </div>
    </div>
  </section>
</template>

<style scoped>
.hero {
  min-height: clamp(36rem, calc(100svh - var(--spacing-topbar) - var(--spacing-tabbar)), 54rem);
}
/* Taller than the space above the headline, so the chin runs down behind the words. */
.hero-face {
  top: 5.5rem;
  left: 50%;
  width: min(80vw, 27rem);
  translate: -50% 0;
}
/* The second line fills the page's width at every size. */
.hero-title {
  font-family: var(--font-display);
  font-size: clamp(3.5rem, 18vw, 6.5rem);
  font-weight: 800;
  line-height: 0.84;
  letter-spacing: 0;
  text-transform: uppercase;
  text-shadow: 0 4px 32px rgb(0 0 0 / 0.55);
}
@media (min-width: 40rem) {
  .hero-title {
    font-size: min(12.4vw, 10.25rem);
    white-space: nowrap;
  }
}
@media (min-width: 64rem) {
  .hero {
    min-height: clamp(37rem, calc(100svh - var(--spacing-topbar)), 54rem);
  }
  .hero-face {
    top: 1rem;
    left: auto;
    right: max(1.5rem, calc(50vw - 39rem));
    width: 34rem;
    translate: none;
  }
}
</style>
