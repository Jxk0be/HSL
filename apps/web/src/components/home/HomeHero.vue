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
    <!-- The stone sinks into the dark behind the headline. -->
    <div class="absolute inset-x-0 bottom-0 -z-10 h-2/5 bg-gradient-to-t from-bg from-30% via-bg/70 lg:h-3/5 to-transparent" aria-hidden="true" />

    <div class="mx-auto flex w-full max-w-7xl flex-1 flex-col px-4 pt-6 pb-10 sm:px-6 sm:pt-10 sm:pb-12">
      <div class="rise">
        <p class="font-heading text-2xl sm:text-3xl">{{ status }}</p>
        <p v-if="next" class="mt-1 flex flex-wrap items-baseline gap-x-3 text-sm text-muted">
          {{ next.label }} in <UiCountdown :to="next.at.toISOString()" size="md" />
        </p>
      </div>

      <!-- Up to lg the face has this space to itself; from lg it stands on the right, behind the headline. -->
      <div class="hero-space"><HeroFace class="hero-face" /></div>

      <h1 id="home-title" class="hero-title rise" style="--rise-delay: 120ms">
        <span class="block">{{ c.headline[0] }}</span>
        <span class="block">{{ c.headline[1] }}</span>
      </h1>
      <div class="rise mt-5 flex flex-col gap-6 lg:flex-row lg:items-center lg:justify-between" style="--rise-delay: 240ms">
        <p class="hidden max-w-lg text-lg text-muted sm:block">{{ c.intro }}</p>
        <div class="hero-actions grid shrink-0 grid-cols-2 gap-2 sm:flex sm:gap-3"><slot name="actions" /></div>
      </div>
    </div>
  </section>
</template>

<style scoped>
.hero {
  min-height: clamp(32rem, calc(100svh - var(--spacing-topbar) - var(--spacing-tabbar)), 54rem);
}
.hero-space {
  position: relative;
  flex: 1;
  min-height: 15rem;
  margin-block: 1rem 0.75rem;
}
/* As tall as the space it's given, whole and centered. */
.hero-face {
  position: absolute;
  z-index: -11;
  inset-block: 0;
  left: 50%;
  translate: -50% 0;
}
/* The second line fills the page's width at every size. */
.hero-title {
  font-family: var(--font-display);
  font-size: min(12.1vw, 10.25rem);
  font-weight: 800;
  line-height: 0.88;
  letter-spacing: 0;
  text-transform: uppercase;
  text-shadow: 0 4px 32px rgb(0 0 0 / 0.55);
  white-space: nowrap;
}
/* Two equal buttons across a phone. */
@media (max-width: 39.99rem) {
  .hero-actions :deep(> *) {
    padding-inline: 0.5rem;
    white-space: nowrap;
  }
}
@media (min-width: 64rem) {
  .hero {
    min-height: clamp(37rem, calc(100svh - var(--spacing-topbar)), 54rem);
  }
  .hero-space {
    position: static;
    min-height: 0;
  }
  /* Taller than the space above the headline, so the chin runs down behind the words. */
  .hero-face {
    inset-block: 1rem auto;
    left: auto;
    right: max(1.5rem, calc(50vw - 39rem));
    width: 34rem;
    translate: none;
  }
  .hero-title {
    font-size: min(12.4vw, 10.25rem);
    line-height: 0.84;
  }
}
</style>
