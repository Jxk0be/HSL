<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import { useReady } from '@/composables/useReady'
import StandingsTable from '@/components/stats/StandingsTable.vue'
import LeaderCard from './LeaderCard.vue'
import { site } from '@/config/site'
import { formatKd, formatWinPct, type LeaderboardRow } from '@/lib/leaderboard'
import { useDivisions, useLeaderboards, useStandings } from '@/composables/useStats'

const props = defineProps<{ seasonId: string; seasonName: string; playoffTeams: number }>()

const seasonId = computed(() => props.seasonId)
const { divisions, loading: divisionsLoading } = useDivisions(seasonId)
const division = ref<string>('league')
watch(divisions, (d) => (division.value = d[0]?.id ?? 'league'), { immediate: true })
const divisionId = computed(() => (division.value === 'league' ? null : division.value))
const tabs = computed(() =>
  divisions.value.length ? divisions.value.map((d) => ({ value: d.id, label: d.name })) : [{ value: 'league', label: 'League' }],
)

const { rows, playoffsStarted, loading } = useStandings(seasonId, divisionId)
const { boards, loading: boardsLoading } = useLeaderboards(seasonId, 3)
// First paint waits for divisions, the table and the leaderboards; later reloads stay in place.
const ready = useReady(() => divisionsLoading.value || loading.value || boardsLoading.value)
const leaders = computed(() => [
  { title: 'K/D', rows: boards.value.kd, value: (r: LeaderboardRow) => formatKd(r.kd) },
  { title: 'Kills', rows: boards.value.kills, value: (r: LeaderboardRow) => String(r.kills) },
  { title: 'Map wins', rows: boards.value.win_pct, value: (r: LeaderboardRow) => formatWinPct(r.win_pct) },
])
const anyTies = computed(() => rows.value.some((r) => r.needs_admin_decision))
</script>

<template>
  <UiLoadGate
    :ready="ready"
    class="grid grid-cols-1 items-start gap-6"
    :class="boards.kd.length ? 'lg:grid-cols-[minmax(0,1fr)_19rem]' : ''"
    label="Loading standings…"
  >
    <UiTabs v-model="division" label="Divisions" :tabs="tabs" variant="pill" hide-single class="min-w-0">
      <UiLoader v-if="loading" size="panel" />
      <UiEmptyState v-else-if="rows.length === 0" title="No teams yet" description="Approved teams appear here once signups close." />
      <template v-else>
        <StandingsTable :rows="rows" :cutoff="!site.playoffsTbd && !playoffsStarted && playoffTeams < rows.length ? playoffTeams : 0" :caption="`${seasonName} standings`" />
        <p class="mt-3 text-sm text-muted">
          Ranked by series win %, then map differential, head-to-head and deciding-map rounds
          (<RouterLink to="/rules#5.4" class="link">rules 5.4 and 5.5</RouterLink>).
          <template v-if="anyTies"><span class="text-text">*</span> Still tied after every tiebreak; league staff decide the order.</template>
        </p>
      </template>
    </UiTabs>

    <section v-if="boards.kd.length" aria-labelledby="leaders-title" class="min-w-0 lg:pt-5">
      <div class="mb-3 flex items-center justify-between gap-3">
        <h2 id="leaders-title" class="font-heading text-2xl">Leaders</h2>
        <RouterLink to="/leaderboard" class="link text-sm">Full leaderboard</RouterLink>
      </div>
      <div class="grid grid-cols-1 gap-3 sm:grid-cols-3 lg:grid-cols-1">
        <LeaderCard v-for="l in leaders" :key="l.title" :title="l.title" :rows="l.rows" :value="l.value" />
      </div>
    </section>
  </UiLoadGate>
</template>
