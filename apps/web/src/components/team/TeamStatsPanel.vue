<script setup lang="ts">
import { computed, ref } from 'vue'
import CardBackdrop from '@/components/cards/CardBackdrop.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiSortHeader from '@/components/ui/UiSortHeader.vue'
import type { TeamPlayerStat } from '@/composables/useStats'
import { formatKd, formatWinPct } from '@/lib/leaderboard'
import { sortRows, type SortState } from '@/lib/tableSort'

/**
 * Team page Stats tab: mode records, team totals and every player who played for the team (caster
 * stats, confirmed regular-season and playoff matches; subs and emergency subs included).
 */
const props = defineProps<{
  modeRecords: { mode: string; wins: number; losses: number }[]
  players: TeamPlayerStat[]
}>()

// Server order (K/D, then kills) until a header is clicked.
const sort = ref<SortState | null>(null)
const rows = computed(() =>
  sortRows(props.players, sort.value, {
    name: (p) => p.name,
    maps: (p) => p.maps_played,
    kills: (p) => p.kills,
    deaths: (p) => p.deaths,
    kd: (p) => p.kd,
    win: (p) => p.win_pct,
  }),
)

const totals = computed(() => {
  const kills = props.players.reduce((s, p) => s + p.kills, 0)
  const deaths = props.players.reduce((s, p) => s + p.deaths, 0)
  return { kills, deaths, kd: kills / Math.max(deaths, 1), players: props.players.length }
})
</script>

<template>
  <div class="flex flex-col gap-8">
    <UiEmptyState v-if="!modeRecords.length && !players.length" title="No stats yet" description="Mode records and player stats appear once matches are confirmed." />

    <section v-if="modeRecords.length" aria-labelledby="team-modes">
      <h2 id="team-modes" class="eyebrow-line mb-3 text-muted">Mode records</h2>
      <dl class="chamfer relative grid grid-cols-2 gap-px overflow-hidden border border-line bg-line sm:grid-cols-3">
        <div v-for="r in modeRecords" :key="r.mode" class="bg-surface p-4">
          <dt class="eyebrow text-muted">{{ r.mode }}</dt>
          <dd class="tnum mt-1 font-heading text-2xl">{{ r.wins }}–{{ r.losses }}</dd>
        </div>
      </dl>
    </section>

    <section v-if="players.length" aria-labelledby="team-players">
      <h2 id="team-players" class="eyebrow-line mb-3 text-muted">Player stats</h2>
      <dl class="chamfer relative mb-4 grid grid-cols-2 gap-px overflow-hidden border border-line bg-line sm:grid-cols-4">
        <div class="bg-surface p-4"><dt class="eyebrow text-muted">Team K/D</dt><dd class="tnum mt-1 font-heading text-2xl">{{ formatKd(totals.kd) }}</dd></div>
        <div class="bg-surface p-4"><dt class="eyebrow text-muted">Kills</dt><dd class="tnum mt-1 font-heading text-2xl">{{ totals.kills }}</dd></div>
        <div class="bg-surface p-4"><dt class="eyebrow text-muted">Deaths</dt><dd class="tnum mt-1 font-heading text-2xl">{{ totals.deaths }}</dd></div>
        <div class="bg-surface p-4"><dt class="eyebrow text-muted">Players used</dt><dd class="tnum mt-1 font-heading text-2xl">{{ totals.players }}</dd></div>
      </dl>
      <div class="chamfer relative overflow-x-auto border border-line bg-surface">
        <table class="w-full text-sm">
          <caption class="sr-only">Player stats for this team, entered by the league's casters</caption>
          <thead>
            <tr class="border-b border-line">
              <UiSortHeader v-model:sort="sort" col="name" label="Player" class="eyebrow px-4 py-2 text-left text-muted" />
              <UiSortHeader v-model:sort="sort" col="maps" label="Maps" numeric class="eyebrow px-3 py-2 text-right text-muted" />
              <UiSortHeader v-model:sort="sort" col="kills" label="Kills" numeric class="eyebrow hidden px-3 py-2 text-right text-muted sm:table-cell" />
              <UiSortHeader v-model:sort="sort" col="deaths" label="Deaths" numeric class="eyebrow hidden px-3 py-2 text-right text-muted sm:table-cell" />
              <UiSortHeader v-model:sort="sort" col="kd" label="K/D" numeric class="eyebrow px-3 py-2 text-right text-muted" />
              <UiSortHeader v-model:sort="sort" col="win" label="Win %" numeric class="eyebrow px-4 py-2 text-right text-muted" />
            </tr>
          </thead>
          <tbody>
            <tr v-for="p in rows" :key="p.player_key" class="border-b border-line last:border-b-0">
              <td class="px-4 py-2">
                <CardBackdrop :card="p.calling_card" still class="-mx-2 -my-1 flex max-w-72 items-center gap-2.5 px-2 py-1">
                  <UiAvatar :src="p.avatar_url" :name="p.name" size="xs" decorative />
                  <RouterLink v-if="p.user_id" :to="`/players/${p.user_id}`" class="min-w-0 truncate font-medium link-hover">{{ p.name }}</RouterLink>
                  <span v-else class="min-w-0 truncate font-medium">{{ p.name }}</span>
                </CardBackdrop>
              </td>
              <td class="tnum px-3 py-2 text-right">{{ p.maps_played }}</td>
              <td class="tnum hidden px-3 py-2 text-right sm:table-cell">{{ p.kills }}</td>
              <td class="tnum hidden px-3 py-2 text-right sm:table-cell">{{ p.deaths }}</td>
              <td class="tnum px-3 py-2 text-right font-semibold">{{ formatKd(p.kd) }}</td>
              <td class="tnum px-4 py-2 text-right">{{ formatWinPct(p.win_pct) }}</td>
            </tr>
          </tbody>
        </table>
      </div>
      <p class="mt-2 text-xs text-muted">Stats are entered by the league's casters and count once a result is confirmed. Preseason doesn't count.</p>
    </section>
  </div>
</template>
