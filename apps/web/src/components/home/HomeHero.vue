<script setup lang="ts">
import { computed, nextTick, onMounted, ref, useTemplateRef } from 'vue'
import { usePreferredReducedMotion } from '@vueuse/core'
import { Pause, Play } from 'lucide-vue-next'
import SeasonTrophyArt from '@/components/trophies/SeasonTrophyArt.vue'
import { heroArt } from './heroArt'
import type { HeroSlide } from '@/lib/homeSlides'

/**
 * Top of the home page: a framed picture with what's going on, and a tab for each slide under it. It moves on by
 * itself (the gold line on the tab is the timer) until someone picks a tab or pauses it, and waits while it's
 * being pointed at or has focus. Reduced motion: it never moves on by itself.
 */
const props = defineProps<{ slides: HeroSlide[] }>()

const at = ref(0)
const still = usePreferredReducedMotion().value === 'reduce'
const playing = ref(!still)
const tabs = useTemplateRef<HTMLButtonElement[]>('tabs')
const active = computed(() => props.slides[Math.min(at.value, props.slides.length - 1)]!)

// The other pictures load once the page is up, so the first one gets the bandwidth.
const loadAll = ref(false)
onMounted(() => setTimeout(() => (loadAll.value = true), 1500))

const next = () => (at.value = (at.value + 1) % props.slides.length)
function pick(i: number) {
  at.value = i
  playing.value = false
}
async function onKey(e: KeyboardEvent) {
  const n = props.slides.length
  const to = { ArrowRight: (at.value + 1) % n, ArrowLeft: (at.value + n - 1) % n, Home: 0, End: n - 1 }[e.key]
  if (to === undefined) return
  e.preventDefault()
  pick(to)
  await nextTick()
  tabs.value?.[to]?.focus()
}
</script>

<template>
  <section class="hero relative" aria-label="What's going on">
    <div class="hero-light" aria-hidden="true" />
    <div class="relative overflow-hidden border border-line-strong bg-bg">
      <div class="stage relative isolate grid">
        <template v-for="(s, i) in slides" :key="s.key">
          <div class="art absolute inset-0 -z-10" :class="i === at ? '' : 'opacity-0'" aria-hidden="true">
            <picture v-if="i === at || loadAll">
              <source media="(max-width: 639px)" :srcset="heroArt[s.art].tall" type="image/avif" />
              <source :srcset="`${heroArt[s.art].wide} 1400w, ${heroArt[s.art].full} 2464w`" sizes="(min-width: 80rem) 77rem, 100vw" type="image/avif" />
              <img :src="heroArt[s.art].fallback" alt="" width="2464" height="1000" decoding="async" class="size-full object-cover object-[45%_50%] max-sm:h-[62%] max-sm:object-top lg:object-[72%_50%]" />
            </picture>
            <div v-if="s.trophy && (i === at || loadAll)" class="trophy absolute"><SeasonTrophyArt :plate="s.trophy" /></div>
            <div class="shade absolute inset-0" />
          </div>

          <!-- Every slide sits in the same grid cell, so the box is as tall as the longest and never jumps. -->
          <div
            :id="`hero-panel-${s.key}`"
            role="tabpanel"
            :aria-labelledby="`hero-tab-${s.key}`"
            class="words col-start-1 row-start-1 flex flex-col items-start justify-end px-5 pb-6 sm:justify-center sm:px-10 sm:py-12 lg:px-12"
            :class="i === at ? 'is-on' : 'invisible opacity-0'"
          >
            <h2 class="hero-title">{{ s.title[0] }} <span class="block text-muted">{{ s.title[1] }}</span></h2>
            <p class="mt-3 max-w-md text-[0.9375rem] sm:max-w-80 lg:max-w-md leading-relaxed text-pretty text-text/85 sm:mt-4 sm:text-base">{{ s.body }}</p>
            <div class="mt-5 flex w-full flex-wrap items-center gap-3 sm:mt-7"><slot name="actions" :slide="s" /></div>
            <slot name="note" />
          </div>
        </template>

        <button
          v-if="!still"
          type="button"
          class="absolute top-3 right-3 grid size-9 place-items-center text-muted hover:text-text sm:top-auto sm:bottom-3"
          :aria-label="playing ? 'Stop changing slides' : 'Change slides automatically'"
          @click="playing = !playing"
        >
          <component :is="playing ? Pause : Play" class="size-4" aria-hidden="true" />
        </button>
      </div>

      <div role="tablist" aria-label="What's going on" class="grid border-t border-line-strong bg-surface" :style="{ gridTemplateColumns: `repeat(${slides.length}, minmax(0, 1fr))` }" @keydown="onKey">
        <button
          v-for="(s, i) in slides"
          :id="`hero-tab-${s.key}`"
          :key="s.key"
          ref="tabs"
          type="button"
          role="tab"
          :aria-selected="i === at"
          :aria-controls="`hero-panel-${s.key}`"
          :tabindex="i === at ? 0 : -1"
          class="ring-focus relative border-l border-line px-2 py-3 text-center text-xs leading-tight font-semibold text-balance transition-colors first:border-l-0 sm:px-5 sm:py-4 sm:text-left sm:text-base"
          :class="i === at ? 'bg-surface-3 text-text' : 'text-muted hover:bg-surface-2 hover:text-text'"
          @click="pick(i)"
        >
          <span v-if="i === at" class="absolute inset-x-0 top-0 h-0.5 bg-accent/25" aria-hidden="true">
            <span class="block h-full bg-accent" :class="playing ? 'timer' : ''" @animationend="next" />
          </span>
          {{ s.tab }}
        </button>
      </div>
    </div>
    <p class="sr-only" aria-live="polite">{{ playing ? '' : active.title.join(' ') }}</p>
  </section>
</template>

<style scoped>
/* Gold light behind the frame. */
.hero-light {
  position: absolute;
  inset: -3rem -4rem 25%;
  pointer-events: none;
  background: radial-gradient(60% 70% at 68% 40%, rgb(213 169 69 / 0.2), transparent 75%);
}
.stage {
  min-height: 33rem;
}
.hero-title {
  font-family: var(--font-display);
  font-size: clamp(2rem, 10vw, 3.5rem);
  font-weight: 800;
  line-height: 0.92;
  text-transform: uppercase;
  text-wrap: balance;
}
.art {
  transition: opacity 500ms ease;
}
.is-on {
  transition: opacity 400ms ease 120ms;
}
/* Phones: the picture on top, the words on solid ink under it. */
.shade {
  background: linear-gradient(to bottom, transparent 28%, rgb(10 10 11 / 0.75) 48%, var(--color-bg) 62%);
}
.trophy {
  top: 0.75rem;
  left: 50%;
  width: 14.5rem;
  translate: -50% 0;
}
.timer {
  transform-origin: left;
  animation: hero-timer 8s linear both;
}
.hero:hover .timer,
.hero:focus-within .timer {
  animation-play-state: paused;
}
@keyframes hero-timer {
  from {
    transform: scaleX(0);
  }
}
@media (min-width: 40rem) {
  .stage {
    min-height: 27rem;
  }
  .hero-title {
    font-size: clamp(3rem, 5.6vw, 4.5rem);
  }
  .shade {
    background: linear-gradient(to right, rgb(10 10 11 / 0.92), rgb(10 10 11 / 0.72) 32%, transparent 62%);
  }
  .trophy {
    top: 50%;
    right: 9%;
    left: auto;
    width: auto;
    height: 98%;
    aspect-ratio: 6 / 7;
    translate: 0 -50%;
  }
}
@media (min-width: 64rem) {
  .stage {
    min-height: 31rem;
  }
}
</style>
