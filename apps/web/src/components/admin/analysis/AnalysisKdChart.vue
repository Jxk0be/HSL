<script setup lang="ts">
import { computed } from 'vue'
import { plotPoints, type ChartPoint } from '@/lib/analysis'

/** K/D per point (season or week) as a small line chart (plain SVG), with the numbers as a list for screen readers. */
const props = defineProps<{ points: ChartPoint[]; label: string }>()

const W = 600
const H = 180
const chart = computed(() => plotPoints(props.points, W, H - 16, 24))
const path = computed(() => chart.value.points.map((p, i) => `${i ? 'L' : 'M'}${p.x.toFixed(1)},${p.y.toFixed(1)}`).join(' '))
/** Where K/D 1.0 sits. */
const evenY = computed(() => 24 + (1 - 1 / chart.value.max) * (H - 16 - 48))
/** Thin the x labels when there are many points. */
const every = computed(() => Math.max(1, Math.ceil(props.points.length / 10)))
</script>

<template>
  <figure class="flex flex-col gap-2">
    <svg :viewBox="`0 0 ${W} ${H}`" class="h-auto w-full overflow-visible" role="img" :aria-label="`${label}, ${points.length} points`">
      <line x1="24" :x2="W - 24" :y1="evenY" :y2="evenY" stroke="var(--color-line-strong)" stroke-dasharray="4 4" />
      <text :x="W - 24" :y="evenY - 6" text-anchor="end" class="fill-[var(--color-faint)] text-[11px]">1.00</text>
      <path v-if="chart.points.length > 1" :d="path" fill="none" stroke="var(--color-text)" stroke-width="2.5" stroke-linejoin="round" stroke-linecap="round" />
      <g v-for="(p, i) in chart.points" :key="`${p.label}-${i}`">
        <circle :cx="p.x" :cy="p.y" r="4.5" fill="var(--color-text)" />
        <text :x="p.x" :y="p.y - 10" text-anchor="middle" class="fill-[var(--color-muted)] text-[11px]">{{ p.value.toFixed(2) }}</text>
        <text v-if="i % every === 0" :x="p.x" :y="H" text-anchor="middle" class="fill-[var(--color-muted)] text-[11px]">{{ p.label }}</text>
      </g>
    </svg>
    <figcaption class="sr-only">
      <ul>
        <li v-for="(p, i) in chart.points" :key="`${p.label}-${i}`">{{ p.label }}: {{ p.value.toFixed(2) }} K/D</li>
      </ul>
    </figcaption>
  </figure>
</template>
