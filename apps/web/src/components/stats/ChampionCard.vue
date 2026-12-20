<script setup lang="ts">
import { Trophy } from 'lucide-vue-next'
import { formatLocalDay } from '@/lib/time'
import { shortGamertag } from '@/lib/players'
import type { Champion } from '@/composables/useStats'

/** A season's champion in the Hall of Champions. `featured` is the newest one, across the page. */
defineProps<{ champion: Champion; featured?: boolean; /** Name the division: the season has several champions. */ division?: boolean }>()
</script>

<template>
  <article
    class="chamfer texture-crack relative isolate flex h-full items-center gap-4 overflow-hidden border bg-surface p-5 sm:gap-8"
    :class="featured ? 'flex-col border-text text-center [--chamfer-line:var(--color-text)] sm:flex-row sm:p-8 sm:text-left' : 'border-line hover:border-muted hover:[--chamfer-line:var(--color-muted)]'"
  >
    <div class="pointer-events-none absolute inset-0 -z-10 overflow-hidden" aria-hidden="true">
      <img v-if="champion.logo_url" :src="champion.logo_url" alt="" class="absolute inset-y-0 left-0 h-full w-2/3 scale-125 object-cover opacity-45 blur-3xl saturate-200" />
      <div class="absolute inset-0 bg-gradient-to-r from-transparent to-surface to-70%" />
    </div>
    <img v-if="champion.logo_url" :src="champion.logo_url" alt="" class="logo-art shrink-0 object-contain mix-blend-lighten" :class="featured ? 'size-40 sm:size-56' : 'size-24 sm:size-28'" />
    <span v-else class="grid shrink-0 place-items-center font-heading text-muted" :class="featured ? 'size-40 text-7xl sm:size-56' : 'size-24 text-4xl'" aria-hidden="true">{{ champion.team_tag }}</span>
    <div class="min-w-0">
      <p class="flex items-center gap-2 text-sm font-semibold text-muted" :class="featured ? 'justify-center sm:justify-start' : ''">
        <Trophy class="size-4 shrink-0" aria-hidden="true" />{{ champion.season_name }}{{ division ? ` ${champion.division_name}` : '' }} champions
      </p>
      <h3 class="mt-2 font-heading leading-none text-balance" :class="featured ? 'text-5xl sm:text-7xl' : 'text-3xl'">
        <RouterLink
          :to="`/teams/${champion.team_id}`"
          class="after:absolute after:inset-0 after:z-[1] focus-visible:outline-none focus-visible:after:shadow-[inset_0_0_0_2px_var(--color-accent)]"
        >{{ champion.team_name }}</RouterLink>
      </h3>
      <p class="mt-3 text-muted">
        Beat {{ champion.opponent_name }} <span class="tnum font-bold text-text">{{ champion.champion_series }}–{{ champion.opponent_series }}</span>
        in the final · {{ formatLocalDay(champion.final_at) }}
      </p>
      <ul v-if="champion.starters.length" class="mt-3 flex flex-wrap gap-x-4 gap-y-1 text-sm font-semibold" :class="featured ? 'justify-center sm:justify-start' : ''" aria-label="Starters in the final">
        <li v-for="p in champion.starters" :key="p">{{ shortGamertag(p) }}</li>
      </ul>
    </div>
  </article>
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
