<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import PageHeader from '@/components/layout/PageHeader.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import { useReady } from '@/composables/useReady'
import { useLeaderboardSeasons } from '@/composables/useStats'
import { useTransactions } from '@/composables/useTransactions'
import {
  TRANSACTION_FILTERS,
  groupByDay,
  isArrival,
  matchesFilter,
  transactionLabel,
  transactionSentence,
  type TransactionFilter,
} from '@/lib/transactions'

const route = useRoute()
const router = useRouter()
const queryValue = (k: string) => (typeof route.query[k] === 'string' && route.query[k] ? (route.query[k] as string) : null)
const season = computed(() => queryValue('season'))
const team = computed(() => queryValue('team'))
function setQuery(k: 'season' | 'team', v: string) {
  const q = { ...route.query, [k]: v || undefined }
  if (k === 'season') delete q.team
  void router.replace({ query: q })
}
const seasonModel = computed({ get: () => season.value ?? '', set: (v: string) => setQuery('season', v) })
const teamModel = computed({ get: () => team.value ?? '', set: (v: string) => setQuery('team', v) })

const { seasons, loading: seasonsLoading } = useLeaderboardSeasons()
const { rows, loading, loadingMore, failed, hasMore, loadMore } = useTransactions(season, team)
const ready = useReady(() => loading.value || seasonsLoading.value)

const filter = ref<TransactionFilter>('all')
const seasonOptions = computed(() => [{ value: '', label: 'All seasons' }, ...seasons.value.map((s) => ({ value: s.id, label: s.name }))])
/** Teams seen in the feed (kept while one team is picked, so the select still lists the others). */
const seenTeams = ref(new Map<string, string>())
watch(season, () => seenTeams.value.clear())
watch(rows, (list) => {
  for (const r of list) seenTeams.value.set(r.team.id, r.team.name)
})
const teamOptions = computed(() => [
  { value: '', label: 'All teams' },
  ...[...seenTeams.value].map(([value, label]) => ({ value, label })).sort((a, b) => a.label.localeCompare(b.label)),
])
const shown = computed(() => rows.value.filter((r) => matchesFilter(r, filter.value)))
const days = computed(() => groupByDay(shown.value))
const multiSeason = computed(() => !season.value && new Set(rows.value.map((r) => r.seasonId)).size > 1)
</script>

<template>
  <div>
    <PageHeader art="trade" eyebrow="Teams" title="Transactions" description="Signings, departures, captain changes and approvals on approved teams, newest first.">
      <template #actions>
        <div class="flex flex-wrap gap-2">
          <div class="w-44"><UiSelect v-model="seasonModel" label="Season" hide-label :options="seasonOptions" /></div>
          <div class="w-44"><UiSelect v-model="teamModel" label="Team" hide-label :options="teamOptions" /></div>
        </div>
      </template>
    </PageHeader>

    <UiLoadGate :ready="ready" class="mx-auto flex max-w-7xl flex-col gap-6 px-4 py-6 sm:px-6">
      <UiTabs v-model="filter" :tabs="TRANSACTION_FILTERS" label="Kind of move" variant="pill" />

      <p v-if="failed && !rows.length" class="text-sm text-muted">Couldn't load the transactions. Refresh the page to try again.</p>
      <UiEmptyState
        v-else-if="!shown.length"
        title="Nothing here yet"
        :description="rows.length ? 'No moves of this kind. Try another filter.' : 'Roster moves on approved teams show up here as they happen.'"
      />

      <template v-else>
        <section v-for="d in days" :key="d.key" :aria-labelledby="`tx-${d.key}`">
          <h2 :id="`tx-${d.key}`" class="eyebrow-line mb-3 text-muted">{{ d.label }}</h2>
          <ol class="chamfer relative border border-line bg-surface">
            <li v-for="t in d.rows" :key="t.id" class="flex items-center gap-3 border-b border-line px-4 py-3 last:border-b-0 sm:px-5">
              <RouterLink :to="`/teams/${t.team.id}`" class="shrink-0 ring-focus" :aria-label="t.team.name">
                <TeamLogo :tag="t.team.tag" :name="t.team.name" :logo-url="t.team.logoUrl" size="sm" decorative />
              </RouterLink>
              <UiAvatar v-if="t.player && t.kind !== 'approved'" :src="t.player.avatarUrl" :name="t.player.name" size="sm" decorative class="hidden shrink-0 sm:block" />
              <div class="min-w-0 flex-1">
                <p class="text-sm leading-snug">
                  <template v-for="(s, i) in transactionSentence(t)" :key="i">
                    <RouterLink v-if="s.kind === 'player'" :to="`/players/${s.id}`" class="font-semibold link-hover">{{ s.text }}</RouterLink>
                    <RouterLink v-else-if="s.kind === 'team'" :to="`/teams/${s.id}`" class="font-semibold link-hover">{{ s.text }}</RouterLink>
                    <span v-else>{{ s.text }}</span>
                  </template>
                </p>
                <p class="mt-0.5 text-xs text-muted">
                  <LeagueTime :iso="t.createdAt" short />
                  <template v-if="multiSeason"> · {{ t.seasonName }}</template>
                </p>
              </div>
              <UiBadge :variant="isArrival(t) ? 'accent' : 'outline'" class="shrink-0">{{ transactionLabel(t) }}</UiBadge>
            </li>
          </ol>
        </section>
        <div v-if="hasMore" class="flex justify-center">
          <UiButton variant="secondary" :disabled="loadingMore" @click="loadMore">{{ loadingMore ? 'Loading…' : 'Load more' }}</UiButton>
        </div>
      </template>
    </UiLoadGate>
  </div>
</template>
