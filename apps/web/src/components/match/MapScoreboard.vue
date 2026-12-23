<script setup lang="ts">
import { computed, ref } from 'vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiSortHeader from '@/components/ui/UiSortHeader.vue'
import type { MatchMapDetail, MatchTeam } from '@/composables/useMatches'
import { mapArt } from '@/lib/mapArt'
import { shortGamertag } from '@/lib/players'
import type { LineupMap } from '@/lib/veto'
import { kdValue, sortRows, type SortState } from '@/lib/tableSort'

/**
 * One map of a match: a header with the map's art behind it (mode, map, score), then the caster
 * stat lines, one table per team (home first) under a row with that team's totals: side by side when
 * there's room, stacked on phones.
 */
const props = defineProps<{
  map: MatchMapDetail
  home: MatchTeam
  away: MatchTeam
  /** From the map veto: who picked the map and who was Team 1 in the lobby. */
  veto?: LineupMap | null
}>()
const tagOf = (id: string | null) => (id === props.home.id ? props.home.tag : props.away.tag)

const art = computed(() => mapArt({ name: props.map.map, imageUrl: props.map.mapImageUrl }))
const scored = computed(() => props.map.homeScore !== null && props.map.awayScore !== null)

// Sorting reorders players within each team; the teams stay home first.
const sort = ref<SortState | null>(null)
const kd = (k: number, d: number) => (d === 0 ? k.toFixed(2) : (k / d).toFixed(2))
const groups = computed(() =>
  [props.home, props.away].map((team) => {
    const players = sortRows(
      props.map.players.filter((p) => p.teamId === team.id),
      sort.value,
      { name: (p) => p.name, kills: (p) => p.kills, deaths: (p) => p.deaths, kd: (p) => kdValue(p.kills, p.deaths) },
    )
    const kills = players.reduce((n, p) => n + p.kills, 0)
    const deaths = players.reduce((n, p) => n + p.deaths, 0)
    return { team, players, kills, deaths, won: props.map.winnerTeamId === team.id }
  }),
)
const titleId = computed(() => `map-${props.map.number}`)
</script>

<template>
  <article class="@container chamfer relative overflow-hidden border border-line bg-surface [--cut:18px]" :aria-labelledby="titleId">
    <header class="relative isolate flex min-h-20 flex-wrap items-end justify-between gap-x-6 gap-y-2 border-b border-line px-4 pt-4 pb-3 sm:min-h-24 sm:px-5">
      <img
        v-if="art"
        :src="art.src"
        alt=""
        loading="lazy"
        decoding="async"
        class="absolute inset-0 -z-20 size-full object-cover grayscale-[0.35]"
      />
      <div v-else class="texture-crack absolute inset-0 -z-20" aria-hidden="true" />
      <!-- Legibility: dark wash from the left (title) and up from the bottom (title and score). -->
      <div class="absolute inset-0 -z-10 bg-gradient-to-r from-bg/90 via-bg/60 to-bg/30" aria-hidden="true" />
      <div class="absolute inset-0 -z-10 bg-gradient-to-t from-bg/90 via-bg/30 to-transparent" aria-hidden="true" />
      <div class="absolute inset-y-0 left-0 w-1 bg-brand" aria-hidden="true" />

      <div class="min-w-0">
        <p class="eyebrow text-text/80 [text-shadow:0_1px_6px_rgb(0_0_0/0.8)]">
          <span class="tnum">Map {{ String(map.number).padStart(2, '0') }}</span> · {{ map.mode }}
        </p>
        <h3 :id="titleId" class="mt-1 font-heading text-3xl leading-none uppercase [text-shadow:0_2px_12px_rgb(0_0_0/0.85)] sm:text-4xl">
          {{ map.map }}
        </h3>
        <p v-if="veto && veto.map === map.map" class="mt-1 text-xs text-text/80 [text-shadow:0_1px_6px_rgb(0_0_0/0.8)]">
          {{ veto.pickedBy ? `Picked by ${tagOf(veto.pickedBy)}` : 'The last map left' }}<template v-if="veto.team1Id"> · Team 1: {{ tagOf(veto.team1Id) }}</template>
        </p>
      </div>
      <p v-if="scored" class="flex items-end gap-3 [text-shadow:0_2px_12px_rgb(0_0_0/0.85)]" :aria-label="`${home.tag} ${map.homeScore}, ${away.tag} ${map.awayScore}`">
        <span class="flex flex-col items-end" aria-hidden="true">
          <span class="flex items-center gap-1.5"><span class="hidden @md:inline-flex"><TeamLogo :tag="home.tag" :logo-url="home.logoUrl" size="sm" decorative /></span><span class="eyebrow" :class="groups[0]!.won ? 'text-text' : 'text-muted'">{{ home.tag }}</span></span>
          <span class="tnum font-heading text-3xl leading-none sm:text-4xl" :class="groups[0]!.won ? 'text-text' : 'text-faint'">{{ map.homeScore }}</span>
        </span>
        <span class="tnum pb-1 font-heading text-2xl text-faint" aria-hidden="true">–</span>
        <span class="flex flex-col items-start" aria-hidden="true">
          <span class="flex items-center gap-1.5"><span class="hidden @md:inline-flex"><TeamLogo :tag="away.tag" :logo-url="away.logoUrl" size="sm" decorative /></span><span class="eyebrow" :class="groups[1]!.won ? 'text-text' : 'text-muted'">{{ away.tag }}</span></span>
          <span class="tnum font-heading text-3xl leading-none sm:text-4xl" :class="groups[1]!.won ? 'text-text' : 'text-faint'">{{ map.awayScore }}</span>
        </span>
      </p>
    </header>

    <div v-if="map.players.length" class="grid grid-cols-1 @2xl:grid-cols-2">
      <div v-for="(g, i) in groups" :key="g.team.id" :class="i > 0 ? 'mt-2 border-t border-line @2xl:mt-0 @2xl:border-t-0 @2xl:border-l' : ''">
        <table class="w-full table-fixed text-sm">
          <caption class="sr-only">Map {{ map.number }}, {{ g.team.name }}: player stats entered by the league's casters</caption>
          <thead>
            <tr class="border-b border-line">
              <UiSortHeader v-model:sort="sort" col="name" label="Player" class="eyebrow px-4 py-1.5 text-left text-muted sm:px-5" />
              <UiSortHeader v-model:sort="sort" col="kills" label="K" numeric title="Kills" class="eyebrow w-14 px-2 py-1.5 text-right text-muted" />
              <UiSortHeader v-model:sort="sort" col="deaths" label="D" numeric title="Deaths" class="eyebrow w-14 px-2 py-1.5 text-right text-muted" />
              <UiSortHeader v-model:sort="sort" col="kd" label="K/D" numeric class="eyebrow w-20 py-1.5 pr-4 pl-2 text-right text-muted sm:pr-5" />
            </tr>
          </thead>
          <tbody>
            <tr class="border-b border-line bg-surface-2">
              <th scope="row" class="px-4 py-1.5 text-left sm:px-5">
                <span class="flex items-center gap-2">
                  <TeamLogo :tag="g.team.tag" :logo-url="g.team.logoUrl" size="sm" decorative />
                  <span class="truncate font-heading text-base" :class="g.won ? 'text-text' : 'text-muted'">{{ g.team.name }}</span>
                  <span v-if="g.won" class="hidden shrink-0 border border-line-strong px-1.5 @md:inline text-[0.65rem] font-semibold tracking-wide text-text uppercase">Won<span class="sr-only"> the map</span></span>
                </span>
              </th>
              <td class="tnum px-2 py-1.5 text-right text-muted"><span class="sr-only">Team kills </span>{{ g.kills }}</td>
              <td class="tnum px-2 py-1.5 text-right text-muted"><span class="sr-only">Team deaths </span>{{ g.deaths }}</td>
              <td class="tnum py-1.5 pr-4 pl-2 text-right text-muted sm:pr-5"><span class="sr-only">Team K/D </span>{{ kd(g.kills, g.deaths) }}</td>
            </tr>
            <tr v-for="p in g.players" :key="p.key" class="border-b border-line last:border-b-0">
              <th scope="row" class="truncate px-4 py-1.5 text-left font-normal sm:px-5">
                <RouterLink v-if="p.userId" :to="`/players/${p.userId}`" class="link-hover" :title="p.name">{{ shortGamertag(p.name) }}</RouterLink>
                <span v-else :title="p.name">{{ shortGamertag(p.name) }}</span>
              </th>
              <td class="tnum px-2 py-1.5 text-right">{{ p.kills }}</td>
              <td class="tnum px-2 py-1.5 text-right">{{ p.deaths }}</td>
              <td class="tnum py-1.5 pr-4 pl-2 text-right font-semibold sm:pr-5">{{ kd(p.kills, p.deaths) }}</td>
            </tr>
            <tr v-if="!g.players.length">
              <td colspan="4" class="px-4 py-1.5 text-muted sm:px-5">No stats entered for {{ g.team.tag }}.</td>
            </tr>
            <!-- Missing stat lines keep their row, so both teams always show 4 lines. -->
            <tr v-for="n in Math.max(0, 4 - Math.max(1, g.players.length))" :key="`empty-${n}`" class="border-b border-line last:border-b-0" aria-hidden="true">
              <td colspan="4" class="px-4 py-1.5 sm:px-5">&nbsp;</td>
            </tr>
          </tbody>
        </table>
      </div>
    </div>
  </article>
</template>
