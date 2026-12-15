<script setup lang="ts">
import { computed, ref } from 'vue'
import CardBackdrop from '@/components/cards/CardBackdrop.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiSortHeader from '@/components/ui/UiSortHeader.vue'
import TeamMapRecords from '@/components/team/TeamMapRecords.vue'
import type { ScoutMode } from '@/lib/scoutReport'
import type { TeamPlayerStat } from '@/composables/useStats'
import { formatKd, formatWinPct } from '@/lib/leaderboard'
import { shortGamertag } from '@/lib/players'
import { sortRows, type SortState } from '@/lib/tableSort'

/**
 * Team page "Maps & stats" tab: map records, team totals and every player who played for the team (caster
 * stats, confirmed matches; subs and emergency subs included). Regular-season and playoff player stats
 * are separate tables: playoffs never count toward the regular season.
 */
const props = withDefaults(defineProps<{
  modes: ScoutMode[]
  players: TeamPlayerStat[]
  playoffPlayers?: TeamPlayerStat[]
}>(), { playoffPlayers: () => [] })

// Server order (K/D, then kills) until a header is clicked; one sort per table.
const sorts = ref<Record<string, SortState | null>>({})
const getters = {
  name: (p: TeamPlayerStat) => p.name,
  maps: (p: TeamPlayerStat) => p.maps_played,
  kills: (p: TeamPlayerStat) => p.kills,
  deaths: (p: TeamPlayerStat) => p.deaths,
  kd: (p: TeamPlayerStat) => p.kd,
  win: (p: TeamPlayerStat) => p.win_pct,
}

function totalsOf(players: TeamPlayerStat[]) {
  const kills = players.reduce((s, p) => s + p.kills, 0)
  const deaths = players.reduce((s, p) => s + p.deaths, 0)
  return { kills, deaths, kd: kills / Math.max(deaths, 1), players: players.length }
}

const tables = computed(() =>
  [
    { key: 'regular', title: props.playoffPlayers.length ? 'Player stats · regular season' : 'Player stats', players: props.players },
    { key: 'playoff', title: 'Player stats · playoffs', players: props.playoffPlayers },
  ]
    .filter((t) => t.players.length)
    .map((t) => ({ ...t, totals: totalsOf(t.players), rows: sortRows(t.players, sorts.value[t.key] ?? null, getters) })),
)
</script>

<template>
  <div class="flex flex-col gap-8">
    <UiEmptyState v-if="!modes.length && !tables.length" title="No stats yet" description="Map records and player stats appear once matches are confirmed." />

    <section v-if="modes.length" aria-labelledby="team-modes">
      <h2 id="team-modes" class="eyebrow-line mb-3 text-muted">Map records</h2>
      <TeamMapRecords :modes="modes" />
      <p class="mt-2 text-xs text-muted">Maps won and lost. Forfeits and preseason have no map records.</p>
    </section>

    <section v-for="t in tables" :key="t.key" :aria-labelledby="`team-players-${t.key}`">
      <h2 :id="`team-players-${t.key}`" class="eyebrow-line mb-3 text-muted">{{ t.title }}</h2>
      <dl class="chamfer relative mb-4 grid grid-cols-2 gap-px overflow-hidden border border-line bg-line sm:grid-cols-4">
        <div class="bg-surface p-4"><dt class="eyebrow text-muted">Team K/D</dt><dd class="tnum mt-1 font-heading text-2xl">{{ formatKd(t.totals.kd) }}</dd></div>
        <div class="bg-surface p-4"><dt class="eyebrow text-muted">Kills</dt><dd class="tnum mt-1 font-heading text-2xl">{{ t.totals.kills }}</dd></div>
        <div class="bg-surface p-4"><dt class="eyebrow text-muted">Deaths</dt><dd class="tnum mt-1 font-heading text-2xl">{{ t.totals.deaths }}</dd></div>
        <div class="bg-surface p-4"><dt class="eyebrow text-muted">Players used</dt><dd class="tnum mt-1 font-heading text-2xl">{{ t.totals.players }}</dd></div>
      </dl>
      <div class="chamfer relative overflow-x-auto border border-line bg-surface">
        <table class="w-full text-sm">
          <caption class="sr-only">{{ t.title }} for this team, entered by the league's casters</caption>
          <thead>
            <tr class="border-b border-line">
              <UiSortHeader v-model:sort="sorts[t.key]" col="name" label="Player" class="eyebrow px-3 py-2 sm:px-4 text-left text-muted" />
              <UiSortHeader v-model:sort="sorts[t.key]" col="maps" label="Maps" numeric class="eyebrow px-1.5 py-2 sm:px-3 text-right text-muted" />
              <UiSortHeader v-model:sort="sorts[t.key]" col="kills" label="Kills" numeric class="eyebrow hidden px-1.5 py-2 sm:px-3 text-right text-muted sm:table-cell" />
              <UiSortHeader v-model:sort="sorts[t.key]" col="deaths" label="Deaths" numeric class="eyebrow hidden px-1.5 py-2 sm:px-3 text-right text-muted sm:table-cell" />
              <UiSortHeader v-model:sort="sorts[t.key]" col="kd" label="K/D" numeric class="eyebrow px-1.5 py-2 sm:px-3 text-right text-muted" />
              <UiSortHeader v-model:sort="sorts[t.key]" col="win" label="Win %" numeric class="eyebrow px-3 py-2 sm:px-4 text-right text-muted" />
            </tr>
          </thead>
          <tbody>
            <tr v-for="p in t.rows" :key="p.player_key" class="border-b border-line last:border-b-0">
              <td class="w-full max-w-0 px-3 py-2 sm:px-4">
                <CardBackdrop :card="p.calling_card" still class="-mx-2 -my-1 flex max-w-72 items-center gap-2.5 px-2 py-1">
                  <UiAvatar :src="p.avatar_url" :name="p.name" size="xs" decorative />
                  <RouterLink v-if="p.user_id" :to="`/players/${p.user_id}`" class="min-w-0 truncate font-medium link-hover">{{ shortGamertag(p.name) }}</RouterLink>
                  <span v-else class="min-w-0 truncate font-medium">{{ shortGamertag(p.name) }}</span>
                </CardBackdrop>
              </td>
              <td class="tnum px-1.5 py-2 sm:px-3 text-right">{{ p.maps_played }}</td>
              <td class="tnum hidden px-1.5 py-2 sm:px-3 text-right sm:table-cell">{{ p.kills }}</td>
              <td class="tnum hidden px-1.5 py-2 sm:px-3 text-right sm:table-cell">{{ p.deaths }}</td>
              <td class="tnum px-1.5 py-2 sm:px-3 text-right font-semibold">{{ formatKd(p.kd) }}</td>
              <td class="tnum px-3 py-2 sm:px-4 text-right">{{ formatWinPct(p.win_pct) }}</td>
            </tr>
          </tbody>
        </table>
      </div>
      <p class="mt-2 text-xs text-muted">
        <template v-if="t.key === 'playoff'">Playoff stats are kept apart and never count toward the regular season.</template>
        <template v-else>Stats are entered by the league's casters and count once a result is confirmed. Regular season only: preseason and playoffs don't count here.</template>
      </p>
    </section>
  </div>
</template>
