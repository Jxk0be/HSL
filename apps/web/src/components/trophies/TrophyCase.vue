<script setup lang="ts">
import LeagueTime from '@/components/match/LeagueTime.vue'
import SeasonTrophyArt from '@/components/trophies/SeasonTrophyArt.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import type { SeasonTrophy } from '@/lib/trophies'

/** The player page's Trophy case: a trophy for every season they won. Not an achievement; show it only when there is one. */
defineProps<{ trophies: SeasonTrophy[] }>()
</script>

<template>
  <section aria-labelledby="trophies-title" class="min-w-0">
    <h2 id="trophies-title" class="eyebrow-line mb-3 text-muted">Trophy case</h2>
    <ul class="grid grid-cols-1 gap-3" :class="trophies.length > 1 ? 'lg:grid-cols-2' : ''">
      <li
        v-for="t in trophies"
        :key="t.key"
        class="chamfer texture-crack card-accent relative isolate flex flex-col items-center gap-x-10 gap-y-4 overflow-hidden border border-line bg-surface px-5 py-6 text-center sm:flex-row sm:px-10 sm:text-left"
      >
        <img
          v-if="t.team.logoUrl"
          :src="t.team.logoUrl"
          alt=""
          class="pointer-events-none absolute inset-y-0 right-0 -z-10 h-full w-2/3 scale-125 object-cover opacity-25 blur-3xl saturate-200"
        />
        <SeasonTrophyArt :plate="t.seasonName" class="w-56 shrink-0 sm:w-64" />
        <div class="min-w-0 max-w-full">
          <h3 class="font-heading leading-[0.95] text-balance" :class="trophies.length > 1 ? 'text-4xl' : 'text-5xl lg:text-7xl'">{{ t.title }}</h3>
          <RouterLink :to="`/teams/${t.team.id}`" class="ring-focus group mt-4 inline-flex max-w-full items-center gap-3 text-left">
            <TeamLogo :tag="t.team.tag" :logo-url="t.team.logoUrl" size="md" decorative />
            <span class="min-w-0 truncate font-heading text-xl underline-offset-4 group-hover:underline">{{ t.team.name }}</span>
          </RouterLink>
          <p v-if="t.final" class="mt-3 text-muted">
            Beat {{ t.final.opponent }} <span class="tnum font-bold text-text">{{ t.final.score }}</span> in the final · <LeagueTime :iso="t.final.at" />
          </p>
          <RouterLink :to="`/season/${t.seasonId}`" class="link mt-3 inline-block text-sm">See the season</RouterLink>
        </div>
      </li>
    </ul>
  </section>
</template>
