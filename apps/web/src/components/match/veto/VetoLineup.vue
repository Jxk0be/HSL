<script setup lang="ts">
import MapRowArt from '@/components/maps/MapRowArt.vue'
import type { LineupMap } from '@/lib/veto'

/** The maps of a series from its veto: mode, map, who picked it and who plays on which side. */
const props = defineProps<{
  lineup: LineupMap[]
  tags: Record<string, string>
  /** Uploaded art by map id; the rest use the bundled art. */
  art?: ReadonlyMap<string, string>
}>()
const tag = (id: string | null) => (id ? (props.tags[id] ?? '?') : '?')
const other = (id: string) => tag(Object.keys(props.tags).find((k) => k !== id) ?? null)
</script>

<template>
  <ol class="grid grid-cols-1 gap-2 sm:grid-cols-2 lg:grid-cols-3" aria-label="Maps from the veto">
    <li v-for="m in lineup" :key="m.number" class="chamfer chamfer-sm relative isolate overflow-hidden border border-line-strong px-4 py-3 [--chamfer-line:var(--color-line-strong)] [text-shadow:0_1px_8px_rgb(0_0_0/0.85)]">
      <MapRowArt :name="m.map" :image-url="art?.get(m.mapId)" />
      <span class="absolute inset-0 -z-10 bg-gradient-to-r from-bg/80 via-bg/50 to-transparent" aria-hidden="true" />
      <p class="text-xs text-text/80"><span class="tnum">{{ m.number }}</span> · {{ m.mode }}</p>
      <p class="font-heading text-2xl leading-tight">{{ m.map }}</p>
      <p class="mt-1 text-xs">
        <span class="text-text/80">{{ m.pickedBy ? `Picked by ${tag(m.pickedBy)}` : 'The last map left' }}</span>
        <template v-if="m.team1Id"><br />Team 1: <strong>{{ tag(m.team1Id) }}</strong> · Team 2: <strong>{{ other(m.team1Id) }}</strong></template>
        <template v-else><br /><span class="text-muted">Sides not chosen yet</span></template>
      </p>
    </li>
  </ol>
</template>
