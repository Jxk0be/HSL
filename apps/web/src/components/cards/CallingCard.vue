<script setup lang="ts">
import { computed, useId, useTemplateRef } from 'vue'
import { useElementSize } from '@vueuse/core'
import emblemUrl from '@/assets/brand/emblem-192.webp'
import { cardArtLayout, type CardImage } from '@/lib/callingCardArt'

/**
 * A calling card: a 15:4 banner (SVG viewBox 600 × 160, or an uploaded image) with the player's
 * name over it. Each SVG design is drawn here; motion is subtle and stops under
 * prefers-reduced-motion. Uploaded cards pass `image` (1920×512 + 960×256 WebP). An animated
 * upload (`image.animated`) plays its original file, except in `still` lists and under reduced
 * motion, which show the still first frame (`image.small`).
 *
 * As a backdrop the art covers its parent while the parent is roughly banner-shaped; in a tall
 * parent (a stacked hero or podium entry on a phone) it sits as a 15:4 banner across the top and
 * fades out, instead of being zoomed in to fill the height (see lib/callingCardArt.ts). Page heroes
 * pass `whole`, which never crops the card: in a wide hero it stands on the right and fades left.
 */
const props = defineProps<{
  /** A built-in id (config/callingCards.ts); ignored when `image` is set. */
  card: string
  /** An uploaded card's files. */
  image?: CardImage | null
  /** CSS object-position for `image` (the Control center's crop preview). */
  imagePosition?: string
  /** Shown bottom-left, like an in-game card. */
  name?: string | null
  /** Team tag or another short label next to the name. */
  tag?: string | null
  /** Accessible name for the art (the card title). */
  label?: string
  /** Background mode: the art fills its (positioned) parent, no frame, no name, hidden from screen readers. */
  backdrop?: boolean
  /** Backdrop only: always show the whole card, never zoomed in (page heroes). */
  whole?: boolean
  /** No motion (long lists, so a page of rows stays cheap). */
  still?: boolean
  /** Load the image right away, even while hidden (menus, so it's there when they open). */
  eager?: boolean
}>()

const root = useTemplateRef<HTMLElement>('root')
const { width, height } = useElementSize(root)
const layout = computed(() => cardArtLayout(width.value, height.value, !!props.backdrop, props.whole))

const uid = useId()
const id = (s: string) => `${uid}-${s}`
const url = (s: string) => `url(#${id(s)})`

/** Closed wobbly loop around (cx, cy): a topographic contour. */
function blob(cx: number, cy: number, rx: number, ry: number, k: number): string {
  const pts: string[] = []
  for (let i = 0; i <= 64; i++) {
    const t = (i / 64) * Math.PI * 2
    const f = 1 + 0.13 * Math.sin(3 * t + k * 0.7) + 0.07 * Math.sin(5 * t + k * 1.3)
    pts.push(`${(cx + Math.cos(t) * rx * f).toFixed(1)},${(cy + Math.sin(t) * ry * f).toFixed(1)}`)
  }
  return `M${pts.join('L')}Z`
}
const contours = computed(() => [
  ...Array.from({ length: 11 }, (_, k) => ({ d: blob(440, 86, 26 + k * 24, 14 + k * 12, k), gold: k === 4 })),
  ...Array.from({ length: 6 }, (_, k) => ({ d: blob(110, 30, 18 + k * 20, 10 + k * 11, k + 3), gold: false })),
])

const ariaLabel = computed(() => `${props.label ?? 'Calling card'}${props.name ? ` for ${props.name}` : ''}`)
</script>

<template>
  <div
    ref="root"
    class="cc overflow-hidden bg-[#0b0b0d]"
    :class="[backdrop ? 'pointer-events-none absolute inset-0' : '@container chamfer relative aspect-[15/4] w-full border border-line', still ? 'cc-still' : '']"
    :role="backdrop ? undefined : 'img'"
    :aria-label="backdrop ? undefined : ariaLabel"
    :aria-hidden="backdrop ? 'true' : undefined"
  >
    <!-- Tall parent: a soft, blurred copy of the image fills the space under the banner (beside a `side` card it only made bands). -->
    <img
      v-if="image && layout.mode === 'banner'"
      :src="image.small"
      alt=""
      aria-hidden="true"
      decoding="async"
      loading="lazy"
      draggable="false"
      class="absolute inset-0 size-full scale-125 object-cover opacity-30 blur-2xl"
    />
    <div
      :class="{
        'absolute inset-0': layout.mode === 'fill',
        'cc-banner absolute inset-x-0 top-0 aspect-[15/4]': layout.mode === 'banner',
        'cc-side absolute inset-y-0 right-0 aspect-[15/4]': layout.mode === 'side',
      }"
    >
    <!-- Only `sizes` needs the measured width; `still` art renders at once, so a hidden menu keeps its card. -->
    <picture v-if="image && (still || layout.drawWidth > 0)">
      <!-- Animated cards: the original plays; reduced motion gets the still first frame. -->
      <source v-if="image.animated && !still" media="(prefers-reduced-motion: reduce)" :srcset="image.small" />
      <img
        :src="still ? image.small : image.src"
        :srcset="still || image.animated ? undefined : `${image.small} 960w, ${image.src} 1920w`"
        :sizes="still || image.animated ? undefined : `${layout.drawWidth}px`"
        alt=""
        aria-hidden="true"
        :decoding="eager ? 'sync' : 'async'"
        :loading="eager ? 'eager' : 'lazy'"
        draggable="false"
        class="absolute inset-0 size-full object-cover object-center"
        :style="imagePosition ? { objectPosition: imagePosition } : undefined"
      />
    </picture>
    <svg v-else-if="!image" viewBox="0 0 600 160" preserveAspectRatio="xMidYMid slice" class="absolute inset-0 size-full" aria-hidden="true">
      <defs>
        <pattern :id="id('scan')" width="4" height="4" patternUnits="userSpaceOnUse">
          <rect width="4" height="1" fill="#fff" opacity="0.05" />
        </pattern>
        <pattern :id="id('diag')" width="10" height="10" patternUnits="userSpaceOnUse" patternTransform="rotate(-30)">
          <rect width="1" height="10" fill="#fff" opacity="0.05" />
        </pattern>
      </defs>

      <!-- ===== The Order (legendary) ===== -->
      <g v-if="card === 'the-order'">
        <defs>
          <linearGradient :id="id('o-bg')" x1="0" x2="1">
            <stop offset="0" stop-color="#070708" />
            <stop offset="0.55" stop-color="#15130f" />
            <stop offset="1" stop-color="#2a2418" />
          </linearGradient>
          <radialGradient :id="id('o-glow')" cx="0.78" cy="0.5" r="0.45">
            <stop offset="0" stop-color="var(--cc-gold)" stop-opacity="0.75" />
            <stop offset="0.6" stop-color="var(--cc-gold)" stop-opacity="0.12" />
            <stop offset="1" stop-color="var(--cc-gold)" stop-opacity="0" />
          </radialGradient>
          <linearGradient :id="id('o-shine')" x1="0" x2="1">
            <stop offset="0" stop-color="#fff" stop-opacity="0" />
            <stop offset="0.5" stop-color="#fff" stop-opacity="0.16" />
            <stop offset="1" stop-color="#fff" stop-opacity="0" />
          </linearGradient>
        </defs>
        <rect width="600" height="160" :fill="url('o-bg')" />
        <rect width="600" height="160" :fill="url('diag')" />
        <circle class="cc-pulse" cx="468" cy="80" r="120" :fill="url('o-glow')" />
        <g stroke="var(--cc-gold)" fill="none" opacity="0.55">
          <circle cx="468" cy="80" r="70" stroke-width="1" />
          <circle class="cc-spin" cx="468" cy="80" r="82" stroke-width="2" stroke-dasharray="4 14" />
          <circle cx="468" cy="80" r="96" stroke-width="0.6" opacity="0.6" />
        </g>
        <image :href="emblemUrl" x="398" y="10" width="140" height="140" preserveAspectRatio="xMidYMid meet" />
        <path d="M0 0 H600 V2 H0Z M0 158 H600 V160 H0Z" fill="var(--cc-gold)" opacity="0.9" />
        <rect class="cc-sweep" x="-200" width="140" height="160" :fill="url('o-shine')" transform="skewX(-20)" />
        <rect width="600" height="160" :fill="url('scan')" />
      </g>

      <!-- ===== Zeroed In (common) ===== -->
      <g v-else-if="card === 'zeroed-in'">
        <defs>
          <radialGradient :id="id('z-bg')" cx="0.78" cy="0.5" r="0.7">
            <stop offset="0" stop-color="#1b1c1f" />
            <stop offset="1" stop-color="#08080a" />
          </radialGradient>
          <pattern :id="id('z-grid')" width="20" height="20" patternUnits="userSpaceOnUse">
            <path d="M20 0 H0 V20" fill="none" stroke="#fff" stroke-opacity="0.04" />
          </pattern>
        </defs>
        <rect width="600" height="160" :fill="url('z-bg')" />
        <rect width="600" height="160" :fill="url('z-grid')" />
        <g fill="none" stroke="#9a9aa2" stroke-opacity="0.5">
          <circle cx="470" cy="80" r="30" />
          <circle cx="470" cy="80" r="58" stroke-dasharray="2 6" />
          <circle cx="470" cy="80" r="90" />
          <circle cx="470" cy="80" r="122" stroke-dasharray="1 10" />
        </g>
        <g stroke="#d6d6dc" stroke-width="1.5">
          <line x1="470" y1="0" x2="470" y2="66" />
          <line x1="470" y1="94" x2="470" y2="160" />
          <line x1="330" y1="80" x2="456" y2="80" />
          <line x1="484" y1="80" x2="600" y2="80" />
        </g>
        <g stroke="#d6d6dc" stroke-opacity="0.6">
          <line v-for="i in 8" :key="i" :x1="470 + i * 14" y1="76" :x2="470 + i * 14" y2="84" />
          <line v-for="i in 4" :key="`v${i}`" x1="466" :y1="80 + i * 14" x2="474" :y2="80 + i * 14" />
        </g>
        <circle class="cc-pulse" cx="470" cy="80" r="3.5" fill="var(--cc-gold)" />
        <g font-family="ui-monospace, monospace" font-size="9" fill="#9a9aa2">
          <text x="565" y="74">200m</text>
          <text x="476" y="150">WIND 0.0</text>
        </g>
      </g>

      <!-- ===== Contour (common) ===== -->
      <g v-else-if="card === 'contour'">
        <rect width="600" height="160" fill="#0b0b0d" />
        <g fill="none" stroke-width="1">
          <path v-for="(c, i) in contours" :key="i" :d="c.d" :stroke="c.gold ? 'var(--cc-gold)' : '#4a4a52'" :stroke-opacity="c.gold ? 0.95 : 0.6" />
        </g>
        <circle class="cc-pulse" cx="440" cy="86" r="4" fill="var(--cc-gold)" />
        <circle cx="440" cy="86" r="10" fill="none" stroke="var(--cc-gold)" stroke-opacity="0.6" />
        <g font-family="ui-monospace, monospace" font-size="9" fill="#7a7a82">
          <text x="452" y="82">OBJ · HP 3</text>
          <text x="590" y="152" text-anchor="end">N 40.7128 · W 74.0060</text>
        </g>
      </g>

    </svg>
    </div>

    <!-- Name plate: readable on every design -->
    <div v-if="!backdrop" class="pointer-events-none absolute inset-0 bg-gradient-to-r from-black/75 via-black/25 to-transparent" aria-hidden="true" />
    <div v-if="name && !backdrop" class="absolute bottom-0 left-0 flex max-w-[65%] items-end gap-[1.2cqw] p-[2.4cqw]" aria-hidden="true">
      <span class="h-[7cqw] w-[0.6cqw] shrink-0 bg-brand" />
      <span class="min-w-0 leading-none">
        <span v-if="tag" class="block font-heading text-[2.6cqw] tracking-[0.2em] text-text/70 uppercase">[{{ tag }}]</span>
        <span class="block truncate font-heading text-[5.4cqw] text-text uppercase drop-shadow-[0_2px_6px_rgba(0,0,0,0.8)]">{{ name }}</span>
      </span>
    </div>
  </div>
</template>

<style scoped>
.cc {
  --cc-gold: #d5a945;
}
.cc-banner {
  mask-image: linear-gradient(to bottom, #000 55%, transparent);
}
.cc-side {
  mask-image: linear-gradient(to right, transparent, #000 35%);
}
.cc-pulse {
  animation: cc-pulse 3s ease-in-out infinite;
}
@keyframes cc-pulse {
  50% {
    opacity: 0.45;
  }
}
.cc-spin {
  transform-origin: 468px 80px;
  animation: cc-spin 24s linear infinite;
}
@keyframes cc-spin {
  to {
    transform: rotate(360deg);
  }
}
.cc-sweep {
  animation: cc-sweep 6s ease-in-out infinite;
}
@keyframes cc-sweep {
  0%,
  20% {
    transform: skewX(-20deg) translateX(0);
  }
  70%,
  100% {
    transform: skewX(-20deg) translateX(1000px);
  }
}
.cc-still :is(.cc-pulse, .cc-spin, .cc-sweep) {
  animation: none;
}
@media (prefers-reduced-motion: reduce) {
  .cc :is(.cc-pulse, .cc-spin, .cc-sweep) {
    animation: none;
  }
}
</style>
