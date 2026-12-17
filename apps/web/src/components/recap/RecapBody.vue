<script setup lang="ts">
import MapRowArt from '@/components/maps/MapRowArt.vue'
import type { RecapHighlight, RecapTile } from '@/lib/recap'

/** A recap's big numbers and highlight cards. */
defineProps<{ tiles: RecapTile[]; highlights: RecapHighlight[] }>()
</script>

<template>
  <div class="flex flex-col gap-6">
    <dl class="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-6">
      <div v-for="t in tiles" :key="t.label" class="chamfer relative flex flex-col gap-1 border border-line bg-surface p-4">
        <dt class="eyebrow text-muted">{{ t.label }}</dt>
        <dd class="tnum font-heading text-4xl leading-none sm:text-5xl">{{ t.value }}</dd>
        <dd v-if="t.hint" class="text-xs text-muted">{{ t.hint }}</dd>
      </div>
    </dl>

    <section v-if="highlights.length" aria-labelledby="recap-highlights">
      <h2 id="recap-highlights" class="eyebrow-line mb-3 text-muted">Highlights</h2>
      <ul class="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-3">
        <li v-for="h in highlights" :key="h.title">
          <component
            :is="h.to ? 'RouterLink' : 'div'"
            :to="h.to ?? undefined"
            class="group/map chamfer relative isolate flex min-h-32 flex-col justify-end gap-1 overflow-hidden border border-line bg-surface p-4 [text-shadow:0_1px_8px_rgb(0_0_0/0.9)]"
            :class="h.to ? 'ring-focus hover:border-line-strong' : ''"
          >
            <MapRowArt v-if="h.map" :name="h.map" />
            <span class="eyebrow text-muted">{{ h.title }}</span>
            <span class="font-heading text-3xl leading-none uppercase">{{ h.value }}</span>
            <span class="text-sm text-text/80">{{ h.detail }}</span>
          </component>
        </li>
      </ul>
    </section>
  </div>
</template>
