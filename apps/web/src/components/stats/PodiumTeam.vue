<script setup lang="ts">
import LastFive from './LastFive.vue'
import type { StandingRow } from '@/composables/useStats'

/** A team on the podium: the logo big, lit by a blurred copy of itself, then the record. */
defineProps<{ row: StandingRow; rank: number }>()
</script>

<template>
  <div class="pointer-events-none absolute inset-0 -z-10 overflow-hidden" aria-hidden="true">
    <img v-if="row.logo_url" :src="row.logo_url" alt="" class="absolute inset-x-0 -top-[10%] h-4/5 w-full scale-125 object-cover opacity-45 blur-2xl saturate-200" loading="lazy" decoding="async" />
    <div class="absolute inset-0 bg-gradient-to-t from-surface from-25% via-surface/60 to-transparent" />
  </div>
  <div class="flex h-full flex-col items-center p-3 text-center @xs:p-5">
    <p class="self-start font-heading text-3xl leading-none @xs:text-5xl" :class="rank === 1 ? '' : 'text-muted'"><span class="sr-only">Rank </span>#{{ rank }}</p>
    <img v-if="row.logo_url" :src="row.logo_url" alt="" loading="lazy" decoding="async" class="logo-art -mt-4 size-24 object-contain mix-blend-lighten @xs:-mt-8" :class="rank === 1 ? '@xs:size-40' : '@xs:size-32'" />
    <span v-else class="grid h-20 place-items-center font-heading text-5xl text-muted @xs:h-28 @xs:text-6xl" aria-hidden="true">{{ row.tag }}</span>
    <p class="mt-2 font-heading text-lg leading-tight text-balance @xs:text-3xl">
      <RouterLink
        :to="`/teams/${row.team_id}`"
        class="line-clamp-2 after:absolute after:inset-0 after:z-[1] focus-visible:outline-none focus-visible:after:shadow-[inset_0_0_0_2px_var(--color-accent)]"
      >{{ row.name }}</RouterLink>
    </p>
    <p class="mt-2 flex items-center gap-3">
      <span class="tnum text-2xl font-bold @xs:text-3xl">{{ row.wins }}–{{ row.losses }}</span>
      <LastFive :results="row.last5" />
    </p>
    <p class="tnum mt-1 text-xs text-muted">{{ row.map_diff > 0 ? '+' : '' }}{{ row.map_diff }} maps</p>
  </div>
</template>

<style scoped>
/* Same soft edges as TeamCard. */
.logo-art {
  mask-image: radial-gradient(closest-side, #000 82%, transparent 100%), linear-gradient(#000, #000);
  mask-size: 100% 100%, 76% 76%;
  mask-position: center;
  mask-repeat: no-repeat;
}
</style>
