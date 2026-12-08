<script setup lang="ts">
import { computed, ref } from 'vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import UiTable from '@/components/ui/UiTable.vue'
import type { TableColumn, TableSort } from '@/components/ui/types'
import AnalysisTierBadge from '@/components/admin/analysis/AnalysisTierBadge.vue'
import { usePlayerAnalysis } from '@/composables/useAnalysis'
import { useLeaderboardSeasons } from '@/composables/useStats'
import { useReady } from '@/composables/useReady'
import { formatKd } from '@/lib/playerStats'
import { matchesSearch, poolMinMaps, sortAnalysis, MIN_MAPS_FOR_TIER, SOLID_SAMPLE_MAPS, type AnalysisRow, type AnalysisSortKey } from '@/lib/analysis'

/** Control center → Analysis: everyone with a counted map, with a suggested skill tier (Admin + Staff). */
const { seasons, loading: seasonsLoading } = useLeaderboardSeasons()
const seasonId = ref('')
const { rows, assessments, loading, error } = usePlayerAnalysis(() => seasonId.value || null)
const ready = useReady(() => loading.value || seasonsLoading.value)

const seasonOptions = computed(() => [{ value: '', label: 'All-time' }, ...seasons.value.map((s) => ({ value: s.id, label: s.name }))])
const scope = computed(() => (seasonId.value ? seasons.value.find((s) => s.id === seasonId.value)?.name ?? 'Season' : 'All-time'))

const search = ref('')
const sort = ref<TableSort | null>({ key: 'kd', dir: 'desc' })
const shown = computed(() => {
  const s = sort.value ?? { key: 'kd', dir: 'desc' as const }
  return sortAnalysis(rows.value.filter((r) => matchesSearch(r, search.value)), s.key as AnalysisSortKey, s.dir, assessments.value)
})
const poolMin = computed(() => poolMinMaps(rows.value))

const phoneSortOptions = [
  { value: 'kd', label: 'K/D' },
  { value: 'tier', label: 'Suggested tier' },
  { value: 'win_pct', label: 'Map win %' },
  { value: 'maps', label: 'Maps played' },
  { value: 'kills', label: 'Kills' },
  { value: 'name', label: 'Name' },
]
const phoneSort = computed({
  get: () => sort.value?.key ?? 'kd',
  set: (key: string) => (sort.value = { key, dir: key === 'name' ? 'asc' : 'desc' }),
})

const columns: TableColumn[] = [
  { key: 'name', label: 'Player', sortable: true },
  { key: 'team', label: 'Team', sortable: true },
  { key: 'seasons', label: 'Seasons', sortable: true, numeric: true },
  { key: 'maps', label: 'Maps', sortable: true, numeric: true },
  { key: 'kills', label: 'Kills', sortable: true, numeric: true },
  { key: 'deaths', label: 'Deaths', sortable: true, numeric: true },
  { key: 'kd', label: 'K/D', sortable: true, numeric: true },
  { key: 'win_pct', label: 'Map win %', sortable: true, numeric: true },
  { key: 'series', label: 'Series', sortable: true, numeric: true },
  { key: 'championships', label: 'Titles', sortable: true, numeric: true },
  { key: 'tier', label: 'Suggested tier', sortable: true },
]
const asRow = (r: unknown) => r as AnalysisRow
const link = (r: AnalysisRow) => `/admin/analysis/${encodeURIComponent(r.player_key)}`
const kindNote = (r: AnalysisRow) =>
  r.kind === 'member' ? 'Not signed in yet' : r.kind === 'imported' ? 'Imported, not claimed' : r.kind === 'other' ? 'No account' : null
</script>

<template>
  <div>
    <PageHeader
      compact
      eyebrow="Control center"
      title="Player Analysis"
      description="Every player's historical and career stats, with a suggested skill tier to help staff judge level. Suggestions are advice, not rulings."
    />
    <div class="mx-auto flex max-w-7xl flex-col gap-5 px-4 py-6 sm:px-6">
      <div class="grid grid-cols-1 gap-3 sm:grid-cols-[14rem_1fr]">
        <UiSelect v-model="seasonId" label="Season" :options="seasonOptions" />
        <UiInput v-model="search" label="Search" placeholder="Name, Activision ID, earlier name or team" autocomplete="off" />
      </div>

      <UiLoadGate :ready="ready" variant="table">
        <p v-if="error" class="text-sm text-loss" role="alert">{{ error }}</p>
        <UiEmptyState
          v-else-if="!rows.length"
          title="No stats yet"
          :description="seasonId ? 'Nobody has a counted map this season yet.' : 'Nobody has a counted map yet.'"
        />
        <div v-else class="flex flex-col gap-4">
          <p class="text-sm text-muted">
            <span class="tnum font-semibold text-text">{{ shown.length }}</span> of {{ rows.length }} players · {{ scope }}
          </p>

          <!-- Phones: a card list -->
          <div class="flex flex-col gap-3 sm:hidden">
            <UiSelect v-model="phoneSort" label="Sort by" :options="phoneSortOptions" />
            <ul class="chamfer relative divide-y divide-line border border-line bg-surface" :aria-label="`${scope} player analysis`">
              <li v-if="!shown.length" class="px-4 py-6 text-sm text-muted">No players match this search.</li>
              <li v-for="r in shown" :key="r.player_key" class="flex flex-col gap-2 px-3 py-3">
                <div class="flex items-center gap-3">
                  <UiAvatar :src="r.avatar_url" :name="r.name" size="xs" decorative />
                  <span class="min-w-0 flex-1">
                    <RouterLink :to="link(r)" class="block truncate font-medium link-hover">{{ r.name }}</RouterLink>
                    <span class="block truncate text-xs text-muted">
                      {{ r.team_tag ?? 'No team' }}<template v-if="kindNote(r)"> · {{ kindNote(r) }}</template><template v-if="r.hidden"> · Hidden</template>
                    </span>
                  </span>
                  <AnalysisTierBadge :assessment="assessments.get(r.player_key)" />
                </div>
                <dl class="grid grid-cols-4 gap-2 text-sm">
                  <div><dt class="eyebrow text-faint">K/D</dt><dd class="tnum font-semibold">{{ formatKd(r.kills, r.deaths) }}</dd></div>
                  <div><dt class="eyebrow text-faint">Win</dt><dd class="tnum font-semibold">{{ r.win_pct.toFixed(0) }}%</dd></div>
                  <div><dt class="eyebrow text-faint">Maps</dt><dd class="tnum font-semibold">{{ r.maps }}</dd></div>
                  <div><dt class="eyebrow text-faint">Series</dt><dd class="tnum font-semibold">{{ r.series_wins }}–{{ r.series_losses }}</dd></div>
                </dl>
              </li>
            </ul>
          </div>

          <div class="hidden sm:block">
            <UiTable v-model:sort="sort" :columns="columns" :rows="shown" row-key="player_key" :caption="`${scope} player analysis`">
              <template #cell-name="{ row }">
                <span class="flex max-w-72 items-center gap-2.5">
                  <UiAvatar :src="asRow(row).avatar_url" :name="asRow(row).name" size="xs" decorative />
                  <span class="min-w-0">
                    <RouterLink :to="link(asRow(row))" class="block truncate font-medium link-hover">{{ asRow(row).name }}</RouterLink>
                    <span v-if="kindNote(asRow(row)) || asRow(row).hidden" class="block truncate text-xs text-muted">
                      {{ [kindNote(asRow(row)), asRow(row).hidden ? 'Hidden from leaderboards' : null].filter(Boolean).join(' · ') }}
                    </span>
                  </span>
                </span>
              </template>
              <template #cell-team="{ row }">
                <span class="text-muted" :title="asRow(row).team_name ?? undefined">{{ asRow(row).team_tag ?? '—' }}</span>
              </template>
              <template #cell-kd="{ row }"><span class="font-semibold">{{ formatKd(asRow(row).kills, asRow(row).deaths) }}</span></template>
              <template #cell-win_pct="{ row }">{{ asRow(row).win_pct.toFixed(1) }}%</template>
              <template #cell-series="{ row }">{{ asRow(row).series_wins }}–{{ asRow(row).series_losses }}</template>
              <template #cell-championships="{ row }">{{ asRow(row).championships || '—' }}</template>
              <template #cell-tier="{ row }"><AnalysisTierBadge :assessment="assessments.get(asRow(row).player_key)" /></template>
              <template #empty>No players match this search.</template>
            </UiTable>
          </div>

          <aside class="flex flex-col gap-2 text-xs text-muted">
            <p>
              <UiBadge variant="outline">How tiers work</UiBadge>
              The suggested tier weighs K/D percentile (65%) and map win % percentile (35%) against the {{ poolMin }}+ map players in this view,
              nudged by recent form. Under {{ MIN_MAPS_FOR_TIER }} maps there's no suggestion; under {{ SOLID_SAMPLE_MAPS }} it's marked as a small sample.
              It's advice for staff, not a ruling, and the league has one division: tiers describe skill only.
            </p>
            <p>
              Stats come from caster stat sheets and the imported Season 1 stats, for confirmed, counted, regular-season and playoff matches.
              There's no damage stat: casters enter kills and deaths only. Ratios are always worked out from summed kills, deaths and maps.
              Stats follow the account, so team and name changes keep one history.
            </p>
          </aside>
        </div>
      </UiLoadGate>
    </div>
  </div>
</template>
