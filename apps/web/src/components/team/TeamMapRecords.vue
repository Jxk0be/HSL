<script setup lang="ts">
import MapRowArt from '@/components/maps/MapRowArt.vue'
import { formatRecord, type ScoutMode } from '@/lib/scoutReport'

/** A team's wins and losses per mode and map: a card per mode, each map's art behind its row. */
defineProps<{ modes: ScoutMode[] }>()
</script>

<template>
  <div class="grid grid-cols-1 gap-3 md:grid-cols-3">
    <section v-for="mode in modes" :key="mode.id" class="chamfer relative flex flex-col border border-line bg-surface" :aria-label="`${mode.name} record`">
      <h3 class="flex items-baseline justify-between gap-3 border-b border-line py-3 pr-5 pl-4">
        <span class="font-heading text-xl leading-tight">{{ mode.name }}</span>
        <span class="tnum text-xl font-bold">{{ formatRecord(mode.theirs) }}</span>
      </h3>
      <ul class="flex flex-1 flex-col">
        <!-- Rows share the height of the tallest card. -->
        <li
          v-for="r in mode.maps"
          :key="r.id"
          class="relative isolate flex min-h-14 flex-1 items-center justify-between gap-3 overflow-hidden border-b border-line pr-5 pl-4 [text-shadow:0_1px_8px_rgb(0_0_0/0.9)] last:border-b-0"
        >
          <MapRowArt :name="r.name" :image-url="r.imageUrl" />
          <span class="min-w-0 truncate font-heading text-xl leading-tight uppercase">{{ r.name }}</span>
          <span class="tnum shrink-0 font-semibold">{{ formatRecord(r.theirs) }}</span>
        </li>
      </ul>
    </section>
  </div>
</template>
