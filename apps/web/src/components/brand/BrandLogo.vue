<script setup lang="ts">
import { computed } from 'vue'
import logoLarge from '@/assets/brand/logo-960.webp'
import logoSmall from '@/assets/brand/logo-480.webp'
import emblem from '@/assets/brand/emblem-192.webp'
import emblemLarge from '@/assets/brand/emblem.png'
import { site } from '@/config/site'

/**
 * The HSL logo (the cracked-stone face artwork; it spells HSL). Variants:
 *  - full:   the artwork with the league name set under it (home, login, footer). `size` is the
 *            artwork's height; the name adds about a third below it.
 *  - lockup: a small emblem beside the name (header and menus; default)
 *  - emblem: the face alone
 * The logo never animates. Files come from scripts/render-brand.py.
 */
const props = withDefaults(
  defineProps<{
    /** Height in px (of the artwork for `full`). */
    size?: number
    variant?: 'full' | 'lockup' | 'emblem'
    /** Decorative when the league name is also given as text nearby (e.g. a labeled link). */
    decorative?: boolean
  }>(),
  { size: 36, variant: 'lockup' },
)

/** Width / height of the trimmed artwork (logo-960.webp). */
const ART_RATIO = 896 / 1202
const artWidth = computed(() => Math.round(props.size * ART_RATIO))
// 480px tall covers anything up to 240px at 2x; bigger uses the 960px file.
const artSrc = computed(() => (props.size * 2 <= 480 ? logoSmall : logoLarge))
const emblemSrc = computed(() => (props.size * 2 <= 192 ? emblem : emblemLarge))
const nameSize = computed(() => Math.max(14, Math.round(props.size * 0.2)))
</script>

<template>
  <span
    v-if="variant === 'full'"
    class="inline-flex shrink-0 flex-col items-center select-none"
    :role="decorative ? undefined : 'img'"
    :aria-label="decorative ? undefined : site.name"
    :aria-hidden="decorative || undefined"
  >
    <img :src="artSrc" :width="artWidth" :height="size" alt="" draggable="false" decoding="async" />
    <span class="mt-[0.15em] flex flex-col items-center font-heading leading-none" :style="{ fontSize: `${nameSize}px` }">
      <!-- Letter spacing also adds a gap after the last letter; the negative margins drop it so every line centers. -->
      <span class="-mr-[0.06em] tracking-[0.06em] text-text">{{ site.wordmark[0] }}</span>
      <span class="mt-[0.2em] h-px w-[1.6em] bg-accent" />
      <span class="mt-[0.7em] -mr-[0.5em] text-[0.42em] tracking-[0.5em] text-muted">{{ site.wordmark[1] }}</span>
    </span>
  </span>
  <span v-else class="inline-flex shrink-0 items-center gap-2.5 select-none" :aria-hidden="decorative || undefined">
    <img
      :src="emblemSrc"
      :width="size"
      :height="size"
      :alt="decorative || variant === 'lockup' ? '' : site.name"
      class="shrink-0"
      draggable="false"
      decoding="async"
    />
    <span v-if="variant === 'lockup'" class="flex flex-col font-heading leading-none">
      <span :style="{ fontSize: `${Math.round(size * 0.5)}px` }" class="tracking-[0.05em] text-text">{{ site.wordmark[0] }}</span>
      <span :style="{ fontSize: `${Math.max(9, Math.round(size * 0.22))}px` }" class="mt-1 tracking-[0.42em] text-muted">{{ site.wordmark[1] }}</span>
    </span>
    <span v-if="variant === 'lockup' && !decorative" class="sr-only">{{ site.name }}</span>
  </span>
</template>
