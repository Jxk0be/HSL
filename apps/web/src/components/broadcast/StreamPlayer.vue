<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { streamEmbed, streamPlatform } from '@/lib/broadcast'
import { slantedPanels } from '@/lib/mapArt'
import BrandLogo from '@/components/brand/BrandLogo.vue'

/**
 * A Twitch, YouTube or Kick player for a stream or replay link. With clickToLoad nothing loads
 * from the streaming site until the viewer presses play. Links that can't be embedded show a
 * "Watch on …" link instead. `art` (images of the maps played) fills the tile until it's played: the streaming
 * sites don't offer a thumbnail without their own API keys.
 */
const props = withDefaults(
  defineProps<{
    url: string
    /** Accessible name for the player, e.g. "NMG vs OWL live". */
    title: string
    chat?: boolean
    clickToLoad?: boolean
    art?: string[]
  }>(),
  { chat: false, clickToLoad: false, art: () => [] },
)

const host = typeof window !== 'undefined' ? window.location.hostname : 'localhost'
const embed = computed(() => streamEmbed(props.url, host))
const loaded = ref(!props.clickToLoad)
watch(
  () => props.url,
  () => (loaded.value = !props.clickToLoad),
)
const panels = computed(() => slantedPanels(props.art.length).map((p, i) => ({ ...p, src: props.art[i]! })))
const platform = computed(() => streamPlatform(props.url))
</script>

<template>
  <div v-if="embed" class="grid grid-cols-1 gap-3" :class="chat && embed.chatSrc ? 'lg:grid-cols-[1fr_22rem]' : ''">
    <div class="chamfer relative aspect-video overflow-hidden border border-line bg-black">
      <iframe
        v-if="loaded"
        :src="embed.src"
        :title="title"
        class="absolute inset-0 size-full"
        allow="autoplay; fullscreen; picture-in-picture; encrypted-media"
        allowfullscreen
        referrerpolicy="strict-origin-when-cross-origin"
      />
      <button
        v-else
        type="button"
        class="group absolute inset-0 grid place-items-center text-text focus-visible:outline-2 focus-visible:-outline-offset-4 focus-visible:outline-accent"
        :class="panels.length ? 'bg-accent-dim' : 'texture-crack bg-surface-2'"
        :aria-label="`Play ${title} (loads the ${embed.platform} player)`"
        @click="loaded = true"
      >
        <template v-if="panels.length">
          <span
            v-for="(p, i) in panels"
            :key="i"
            class="absolute inset-y-0 overflow-hidden"
            :style="{ left: `${p.left}%`, width: `${p.width}%`, clipPath: p.clip }"
            aria-hidden="true"
          >
            <img
              :src="p.src"
              alt=""
              loading="lazy"
              decoding="async"
              class="size-full object-cover grayscale-[0.75] transition duration-500 group-hover:scale-105 group-hover:grayscale-[0.2] motion-reduce:transition-none motion-reduce:group-hover:scale-100"
            />
            <!-- The site's ink over the art; it lifts a little on hover. -->
            <span class="absolute inset-0 bg-bg/55 transition-colors duration-500 group-hover:bg-bg/30 motion-reduce:transition-none" />
            <span class="absolute inset-0 bg-gradient-to-t from-bg via-bg/20 to-bg/50" />
          </span>
          <!-- Cracked stone across the whole tile, as on the heroes; two layers so it shows over a photo. -->
          <span class="texture-crack pointer-events-none absolute inset-0" aria-hidden="true" />
          <span class="texture-crack pointer-events-none absolute inset-0" aria-hidden="true" />
          <span class="eyebrow absolute top-2.5 left-3 text-text [text-shadow:0_1px_6px_rgb(0_0_0/0.9)]" aria-hidden="true">{{ embed.platform }}</span>
          <span class="absolute right-3 bottom-2.5" aria-hidden="true"><BrandLogo variant="emblem" :size="44" decorative /></span>
        </template>
        <span class="relative flex flex-col items-center gap-3">
          <span class="grid size-16 place-items-center rounded-full bg-brand text-on-brand shadow-lg transition group-hover:scale-105 group-hover:bg-brand-strong motion-reduce:group-hover:scale-100" aria-hidden="true">
            <svg viewBox="0 0 20 20" class="ml-1 size-7" fill="currentColor"><path d="M6 4l10 6-10 6z" /></svg>
          </span>
          <template v-if="!panels.length">
            <span class="text-sm">Play {{ title }}</span>
            <span class="text-xs text-muted">Loads the {{ embed.platform }} player</span>
          </template>
        </span>
      </button>
    </div>
    <div v-if="chat && embed.chatSrc && loaded" class="hidden h-full min-h-[24rem] overflow-hidden border border-line lg:block">
      <iframe :src="embed.chatSrc" :title="`${title} chat`" class="size-full" />
    </div>
  </div>
  <a
    v-else
    :href="url"
    target="_blank"
    rel="noopener noreferrer"
    class="chamfer texture-crack ring-focus relative flex aspect-video items-center justify-center border border-line bg-surface-2 text-text hover:bg-surface-3"
  >
    Watch on {{ platform }}<span class="sr-only"> (opens in a new tab)</span>
  </a>
</template>
