<script setup lang="ts">
import EightsTierMark from './EightsTierMark.vue'
import { IRIDESCENT_MIN_GAMES, IRIDESCENT_SPOTS, START_RATING, TIERS, tierRange, type Tier, type TierId } from '@/lib/eightsTiers'

/** The 8s skill tiers as a ladder: each with its Elo range and how many players hold it. `mine` marks the viewer's. */
defineProps<{ counts: Record<TierId, number>; mine?: Tier | null }>()

// Highest first: the top of the ladder on phones. From sm the row is reversed, so it climbs to the right.
const ladder = [...TIERS].reverse()
</script>

<template>
  <section aria-labelledby="tiers8-title">
    <h2 id="tiers8-title" class="font-heading text-2xl sm:text-3xl">Skill tiers</h2>
    <p class="mt-1 text-sm text-muted">
      Everyone starts at {{ START_RATING }} Elo and gets a tier after one confirmed game. Iridescent belongs to the top {{ IRIDESCENT_SPOTS }} players with {{ IRIDESCENT_MIN_GAMES }}+ games.
    </p>
    <ol class="mt-4 flex flex-col gap-2 sm:flex-row-reverse">
      <li
        v-for="t in ladder"
        :key="t.id"
        class="relative isolate flex min-w-0 flex-1 items-center gap-3 overflow-hidden border bg-surface px-3 py-2 sm:flex-col sm:gap-1 sm:px-1 sm:py-5 sm:text-center"
        :class="mine?.id === t.id ? 'border-text' : 'border-line'"
      >
        <span class="pointer-events-none absolute inset-0 -z-10 opacity-20" :style="{ background: `radial-gradient(circle at 50% 0%, ${t.color}, transparent 70%)` }" aria-hidden="true" />
        <EightsTierMark :tier="t" bare :size="36" />
        <span class="font-heading text-lg sm:mt-2 lg:text-xl" :style="{ color: t.color }" aria-hidden="true">{{ t.name }}</span>
        <span class="tnum text-xs max-sm:ml-auto">{{ t.id === 'iridescent' ? `Top ${IRIDESCENT_SPOTS}` : tierRange(t) }}</span>
        <span class="tnum min-w-18 text-right text-xs text-muted sm:w-auto sm:min-w-0 sm:text-center">{{ counts[t.id] }} {{ counts[t.id] === 1 ? 'player' : 'players' }}</span>
        <span v-if="mine?.id === t.id" class="text-xs font-semibold">You</span>
      </li>
    </ol>
  </section>
</template>
