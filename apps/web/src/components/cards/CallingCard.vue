<script setup lang="ts">
import { computed, useId, useTemplateRef } from 'vue'
import { useElementSize } from '@vueuse/core'
import emblemUrl from '@/assets/brand/emblem-192.webp'
import { mulberry32 } from '@/lib/schedule'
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
 * fades out, instead of being zoomed in to fill the height (see lib/callingCardArt.ts).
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
  /** No motion (long lists, so a page of rows stays cheap). */
  still?: boolean
}>()

const root = useTemplateRef<HTMLElement>('root')
const { width, height } = useElementSize(root)
const layout = computed(() => cardArtLayout(width.value, height.value, !!props.backdrop))

const uid = useId()
const id = (s: string) => `${uid}-${s}`
const url = (s: string) => `url(#${id(s)})`

// ---- Seeded art (stable between renders) ---------------------------------------------
const rand = (seed: number) => mulberry32(seed)

const streaks = computed(() => {
  const r = rand(7)
  return Array.from({ length: 20 }, (_, i) => ({
    y: 8 + r() * 144,
    w: 60 + r() * 220,
    h: 1.5 + r() * (i % 4 === 0 ? 7 : 3),
    x: r() * 600,
    gold: r() < 0.45,
    dur: 1.6 + r() * 2.4,
    delay: -r() * 4,
    o: 0.35 + r() * 0.6,
  }))
})

const glitch = computed(() => {
  const r = rand(11)
  return Array.from({ length: 24 }, () => ({
    x: r() * 600,
    y: r() * 160,
    w: 20 + r() * 180,
    h: 2 + r() * 10,
    fill: r() < 0.3 ? 'var(--cc-gold)' : r() < 0.6 ? '#ece7de' : '#5a5a60',
    o: 0.08 + r() * 0.35,
    dur: 0.6 + r() * 2.2,
    delay: -r() * 3,
  }))
})

const embers = computed(() => {
  const r = rand(23)
  return Array.from({ length: 30 }, () => ({
    cx: 180 + r() * 420,
    cy: 150 + r() * 20,
    rad: 0.8 + r() * 2.2,
    dur: 4 + r() * 6,
    delay: -r() * 10,
    drift: (r() - 0.5) * 60,
  }))
})

const skyline = computed(() => {
  const r = rand(31)
  const buildings: { x: number; w: number; h: number }[] = []
  for (let x = 150; x < 610; ) {
    const w = 18 + r() * 34
    buildings.push({ x, w, h: 30 + r() * 85 })
    x += w + r() * 4
  }
  const windows: { x: number; y: number; gold: boolean }[] = []
  for (const b of buildings) {
    for (let wy = 160 - b.h + 8; wy < 152; wy += 9) {
      for (let wx = b.x + 4; wx < b.x + b.w - 5; wx += 7) {
        const p = r()
        if (p < 0.22) windows.push({ x: wx, y: wy, gold: p < 0.03 })
      }
    }
  }
  return { buildings, windows }
})

const stars = computed(() => {
  const r = rand(5)
  return Array.from({ length: 40 }, () => ({ x: r() * 600, y: r() * 90, rad: 0.4 + r() * 0.9, o: 0.2 + r() * 0.6 }))
})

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

/** Pointy-top hexagon outline centered at (cx, cy), radius 20. */
function hex(cx: number, cy: number): string {
  const p = Array.from({ length: 6 }, (_, i) => {
    const a = (Math.PI / 3) * i - Math.PI / 2
    return `${(cx + 20 * Math.cos(a)).toFixed(2)},${(cy + 20 * Math.sin(a)).toFixed(2)}`
  })
  return `M${p.join('L')}Z`
}
const hexTile = [hex(17.32, 20), hex(0, 50), hex(34.64, 50), hex(0, -10), hex(34.64, -10)].join(' ')

// Grid Lock: perspective floor converging on (300, 100).
const gridVerticals = Array.from({ length: 25 }, (_, i) => -600 + i * 75)
const gridHorizontals = Array.from({ length: 9 }, (_, i) => 100 + 60 * (1 - 1 / (1 + (i + 1) * 0.42)) * 1.6)

const circuitPaths = [
  'M0 30 H120 L140 50 H260 L280 30 H360',
  'M0 70 H80 L100 90 H210 L230 110 H330 L350 90 H600',
  'M40 160 V130 L60 110 H150',
  'M600 20 H500 L480 40 H400 L380 60 H300',
  'M600 130 H520 L500 110 H420 L400 130 H300 L280 150 H180',
  'M200 0 V20 L220 40 V60',
  'M460 160 V140 L440 120 V80 L460 60 H560',
]
const circuitNodes = [
  [120, 30], [260, 50], [360, 30], [210, 90], [330, 110], [150, 110], [400, 40], [300, 60],
  [420, 110], [180, 150], [220, 60], [440, 80], [560, 60], [80, 70],
] as const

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
    <!-- Tall parent: a soft, blurred copy of the image fills the space under the banner. -->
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
    <div :class="layout.mode === 'banner' ? 'cc-banner absolute inset-x-0 top-0 aspect-[15/4]' : 'absolute inset-0'">
    <picture v-if="image && layout.drawWidth > 0">
      <!-- Animated cards: the original plays; reduced motion gets the still first frame. -->
      <source v-if="image.animated && !still" media="(prefers-reduced-motion: reduce)" :srcset="image.small" />
      <img
        :src="still ? image.small : image.src"
        :srcset="still || image.animated ? undefined : `${image.small} 960w, ${image.src} 1920w`"
        :sizes="still || image.animated ? undefined : `${layout.drawWidth}px`"
        alt=""
        aria-hidden="true"
        decoding="async"
        loading="lazy"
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

      <!-- ===== Night Shift (epic) ===== -->
      <g v-else-if="card === 'night-shift'">
        <defs>
          <linearGradient :id="id('n-sky')" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0" stop-color="#060609" />
            <stop offset="0.7" stop-color="#16140f" />
            <stop offset="1" stop-color="#2a2418" />
          </linearGradient>
          <radialGradient :id="id('n-moon')" cx="0.4" cy="0.4" r="0.7">
            <stop offset="0" stop-color="#e7c778" />
            <stop offset="0.6" stop-color="var(--cc-gold)" />
            <stop offset="1" stop-color="#6b5627" />
          </radialGradient>
          <linearGradient :id="id('n-beam')" x1="0" y1="1" x2="0" y2="0">
            <stop offset="0" stop-color="#fff" stop-opacity="0.22" />
            <stop offset="1" stop-color="#fff" stop-opacity="0" />
          </linearGradient>
        </defs>
        <rect width="600" height="160" :fill="url('n-sky')" />
        <circle v-for="(s, i) in stars" :key="i" class="cc-twinkle" :style="{ animationDelay: `${-i * 0.37}s` }" :cx="s.x" :cy="s.y" :r="s.rad" fill="#fff" :opacity="s.o" />
        <circle cx="470" cy="62" r="70" fill="var(--cc-gold)" opacity="0.12" />
        <circle cx="470" cy="62" r="44" :fill="url('n-moon')" />
        <polygon class="cc-beam" style="transform-origin: 250px 160px" points="244,160 256,160 300,-20 200,-20" :fill="url('n-beam')" />
        <polygon class="cc-beam cc-beam-b" style="transform-origin: 540px 160px" points="534,160 546,160 600,-20 500,-20" :fill="url('n-beam')" />
        <rect v-for="(b, i) in skyline.buildings" :key="`b${i}`" :x="b.x" :y="160 - b.h" :width="b.w" :height="b.h" fill="#050506" />
        <rect
          v-for="(w, i) in skyline.windows"
          :key="`w${i}`"
          :x="w.x"
          :y="w.y"
          width="3"
          height="4"
          :fill="w.gold ? 'var(--cc-gold)' : '#ece7de'"
          :opacity="w.gold ? 0.9 : 0.55"
        />
        <rect width="600" height="160" :fill="url('scan')" />
      </g>

      <!-- ===== Grid Lock (epic) ===== -->
      <g v-else-if="card === 'grid-lock'">
        <defs>
          <linearGradient :id="id('g-sky')" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0" stop-color="#070709" />
            <stop offset="1" stop-color="#2e2819" />
          </linearGradient>
          <linearGradient :id="id('g-sun')" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0" stop-color="#e7c778" />
            <stop offset="1" stop-color="var(--cc-gold)" />
          </linearGradient>
          <mask :id="id('g-cuts')">
            <rect width="600" height="160" fill="#fff" />
            <rect v-for="i in 6" :key="i" x="300" :y="58 + i * 7" width="300" :height="1 + i * 0.7" fill="#000" />
          </mask>
          <clipPath :id="id('g-floor')"><rect y="100" width="600" height="60" /></clipPath>
        </defs>
        <rect width="600" height="100" :fill="url('g-sky')" />
        <circle cx="430" cy="100" r="64" :fill="url('g-sun')" :mask="url('g-cuts')" />
        <rect y="99" width="600" height="61" fill="#0c0b09" />
        <g :clip-path="url('g-floor')" stroke="var(--cc-gold)" stroke-width="1" opacity="0.8">
          <line v-for="x in gridVerticals" :key="x" x1="300" y1="100" :x2="x * 1.6 - 180" y2="160" />
          <g class="cc-grid">
            <line v-for="y in gridHorizontals" :key="y" x1="0" :y1="y" x2="600" :y2="y" />
          </g>
        </g>
        <line x1="0" y1="100" x2="600" y2="100" stroke="#e7c778" stroke-width="1.5" />
        <rect width="600" height="160" :fill="url('scan')" />
      </g>

      <!-- ===== Ashfall (epic) ===== -->
      <g v-else-if="card === 'ashfall'">
        <defs>
          <linearGradient :id="id('a-sky')" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0" stop-color="#0c0b0a" />
            <stop offset="1" stop-color="#2c2619" />
          </linearGradient>
          <radialGradient :id="id('a-glow')" cx="0.72" cy="0.95" r="0.75">
            <stop offset="0" stop-color="#d5a945" stop-opacity="0.9" />
            <stop offset="0.45" stop-color="var(--cc-gold)" stop-opacity="0.35" />
            <stop offset="1" stop-color="#d5a945" stop-opacity="0" />
          </radialGradient>
        </defs>
        <rect width="600" height="160" :fill="url('a-sky')" />
        <rect width="600" height="160" :fill="url('a-glow')" />
        <polygon points="0,160 0,110 60,90 120,105 190,70 250,95 320,60 390,92 450,75 520,98 600,80 600,160" fill="#1d1a14" />
        <polyline points="0,110 60,90 120,105 190,70 250,95 320,60 390,92 450,75 520,98 600,80" fill="none" stroke="#e7c778" stroke-opacity="0.55" stroke-width="1.2" />
        <polygon points="0,160 0,130 80,118 150,128 230,104 300,124 380,110 460,126 540,108 600,120 600,160" fill="#0b0a09" />
        <circle
          v-for="(e, i) in embers"
          :key="i"
          class="cc-ember"
          :style="{ animationDuration: `${e.dur}s`, animationDelay: `${e.delay}s`, '--drift': `${e.drift}px` }"
          :cx="e.cx"
          :cy="e.cy"
          :r="e.rad"
          :fill="i % 3 === 0 ? '#ece7de' : 'var(--cc-gold)'"
        />
        <rect width="600" height="160" :fill="url('scan')" />
      </g>

      <!-- ===== Redline (rare) ===== -->
      <g v-else-if="card === 'redline'">
        <defs>
          <linearGradient :id="id('r-bg')" x1="0" x2="1">
            <stop offset="0" stop-color="#050506" />
            <stop offset="1" stop-color="#1a1712" />
          </linearGradient>
        </defs>
        <rect width="600" height="160" :fill="url('r-bg')" />
        <g transform="skewX(-25)">
          <rect
            v-for="(s, i) in streaks"
            :key="i"
            class="cc-streak"
            :style="{ animationDuration: `${s.dur}s`, animationDelay: `${s.delay}s` }"
            :x="s.x"
            :y="s.y"
            :width="s.w"
            :height="s.h"
            :fill="s.gold ? 'var(--cc-gold)' : '#8a8a92'"
            :opacity="s.o"
          />
        </g>
        <path d="M600 0 L470 160 H430 L560 0Z" fill="var(--cc-gold)" opacity="0.85" />
        <path d="M545 0 L415 160 H400 L530 0Z" fill="var(--cc-gold)" opacity="0.45" />
        <rect width="600" height="160" :fill="url('scan')" />
      </g>

      <!-- ===== Signal Lost (rare) ===== -->
      <g v-else-if="card === 'signal-lost'">
        <rect width="600" height="160" fill="#09090b" />
        <rect width="600" height="160" :fill="url('scan')" />
        <rect
          v-for="(b, i) in glitch"
          :key="i"
          class="cc-glitch"
          :style="{ animationDuration: `${b.dur}s`, animationDelay: `${b.delay}s` }"
          :x="b.x"
          :y="b.y"
          :width="b.w"
          :height="b.h"
          :fill="b.fill"
          :opacity="b.o"
        />
        <g style="font-family: var(--font-display)" font-size="64" font-weight="700" text-anchor="end" letter-spacing="4">
          <text class="cc-jitter-a" x="590" y="96" fill="var(--cc-gold)" opacity="0.85">HELL SENT</text>
          <text class="cc-jitter-b" x="590" y="96" fill="#a29d95" opacity="0.35">HELL SENT</text>
          <text x="588" y="94" fill="#ece7de" opacity="0.9">HELL SENT</text>
        </g>
        <rect class="cc-roll" y="-20" width="600" height="14" fill="#fff" opacity="0.06" />
      </g>

      <!-- ===== Backdoor (rare) ===== -->
      <g v-else-if="card === 'backdoor'">
        <rect width="600" height="160" fill="#08090a" />
        <rect width="600" height="160" :fill="url('diag')" />
        <g fill="none" stroke="#2c2f33" stroke-width="2">
          <path v-for="(d, i) in circuitPaths" :key="i" :d="d" />
        </g>
        <g fill="none" stroke="var(--cc-gold)" stroke-width="2.5" stroke-linecap="round">
          <path class="cc-signal" :d="circuitPaths[1]" />
          <path class="cc-signal cc-signal-b" :d="circuitPaths[4]" />
          <path class="cc-signal cc-signal-c" :d="circuitPaths[3]" />
        </g>
        <g v-for="([x, y], i) in circuitNodes" :key="i">
          <circle :cx="x" :cy="y" r="5" fill="#08090a" stroke="#3a3e44" stroke-width="2" />
          <circle v-if="i % 3 === 0" class="cc-pulse" :cx="x" :cy="y" r="2" fill="var(--cc-gold)" />
        </g>
        <rect x="470" y="48" width="70" height="56" rx="3" fill="#0f1012" stroke="#3a3e44" />
        <g stroke="#3a3e44">
          <line v-for="i in 6" :key="`t${i}`" :x1="474 + i * 9" y1="44" :x2="474 + i * 9" y2="48" />
          <line v-for="i in 6" :key="`b${i}`" :x1="474 + i * 9" y1="104" :x2="474 + i * 9" y2="108" />
        </g>
        <text x="505" y="81" text-anchor="middle" font-family="ui-monospace, monospace" font-size="11" fill="var(--cc-gold)">HSL-0x1</text>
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

      <!-- ===== Hex Plate (common) ===== -->
      <g v-else-if="card === 'hex-plate'">
        <defs>
          <pattern :id="id('h-hex')" width="34.64" height="60" patternUnits="userSpaceOnUse">
            <path :d="hexTile" fill="none" stroke="#3a3b40" stroke-width="1.4" />
          </pattern>
          <linearGradient :id="id('h-bg')" x1="0" x2="1">
            <stop offset="0" stop-color="#0b0b0d" />
            <stop offset="1" stop-color="#18181b" />
          </linearGradient>
          <linearGradient :id="id('h-shine')" x1="0" x2="1">
            <stop offset="0" stop-color="var(--cc-gold)" stop-opacity="0" />
            <stop offset="0.5" stop-color="var(--cc-gold)" stop-opacity="0.45" />
            <stop offset="1" stop-color="var(--cc-gold)" stop-opacity="0" />
          </linearGradient>
          <mask :id="id('h-mask')"><rect width="600" height="160" :fill="url('h-hex')" /></mask>
        </defs>
        <rect width="600" height="160" :fill="url('h-bg')" />
        <rect width="600" height="160" :fill="url('h-hex')" />
        <g :mask="url('h-mask')">
          <rect class="cc-sweep" x="-200" width="160" height="160" :fill="url('h-shine')" transform="skewX(-20)" />
        </g>
        <path d="M600 0 V160 H540 L600 100Z" fill="var(--cc-gold)" opacity="0.7" />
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
.cc-twinkle {
  animation: cc-pulse 4s ease-in-out infinite;
}
.cc-beam {
  animation: cc-beam 9s ease-in-out infinite alternate;
}
.cc-beam-b {
  animation-duration: 12s;
  animation-direction: alternate-reverse;
}
@keyframes cc-beam {
  from {
    transform: rotate(-18deg);
  }
  to {
    transform: rotate(18deg);
  }
}
.cc-grid {
  animation: cc-grid 2.4s linear infinite;
}
@keyframes cc-grid {
  to {
    transform: translateY(9px);
  }
}
.cc-ember {
  animation-name: cc-ember;
  animation-timing-function: linear;
  animation-iteration-count: infinite;
}
@keyframes cc-ember {
  0% {
    transform: translate(0, 0);
    opacity: 0;
  }
  15% {
    opacity: 1;
  }
  100% {
    transform: translate(var(--drift), -170px);
    opacity: 0;
  }
}
.cc-streak {
  animation-name: cc-streak;
  animation-timing-function: linear;
  animation-iteration-count: infinite;
}
@keyframes cc-streak {
  from {
    transform: translateX(300px);
  }
  to {
    transform: translateX(-700px);
  }
}
.cc-glitch {
  animation-name: cc-glitch;
  animation-timing-function: steps(1);
  animation-iteration-count: infinite;
}
@keyframes cc-glitch {
  0% {
    transform: translateX(0);
  }
  30% {
    transform: translateX(-24px);
  }
  55% {
    transform: translateX(18px);
    opacity: 0;
  }
  80% {
    transform: translateX(-6px);
  }
}
.cc-jitter-a {
  animation: cc-jitter 2.8s steps(1) infinite;
}
.cc-jitter-b {
  animation: cc-jitter 3.4s steps(1) infinite reverse;
}
@keyframes cc-jitter {
  0%,
  100% {
    transform: translate(3px, 1px);
  }
  40% {
    transform: translate(-4px, 0);
  }
  42% {
    transform: translate(6px, -2px);
  }
  70% {
    transform: translate(-2px, 2px);
  }
}
.cc-roll {
  animation: cc-roll 5s linear infinite;
}
@keyframes cc-roll {
  to {
    transform: translateY(200px);
  }
}
.cc-signal {
  stroke-dasharray: 40 900;
  animation: cc-signal 3.2s linear infinite;
}
.cc-signal-b {
  animation-duration: 4.1s;
  animation-delay: -1.3s;
}
.cc-signal-c {
  animation-duration: 3.7s;
  animation-delay: -2.2s;
}
@keyframes cc-signal {
  from {
    stroke-dashoffset: 940;
  }
  to {
    stroke-dashoffset: 0;
  }
}
.cc-still :is(.cc-pulse, .cc-spin, .cc-sweep, .cc-twinkle, .cc-beam, .cc-grid, .cc-ember, .cc-streak, .cc-glitch, .cc-jitter-a, .cc-jitter-b, .cc-roll, .cc-signal) {
  animation: none;
}
.cc-still .cc-ember {
  opacity: 0.6;
}
@media (prefers-reduced-motion: reduce) {
  .cc :is(.cc-pulse, .cc-spin, .cc-sweep, .cc-twinkle, .cc-beam, .cc-grid, .cc-ember, .cc-streak, .cc-glitch, .cc-jitter-a, .cc-jitter-b, .cc-roll, .cc-signal) {
    animation: none;
  }
  .cc .cc-ember {
    opacity: 0.6;
  }
}
</style>
