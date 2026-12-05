<script setup lang="ts">
import CardBackdrop from '@/components/cards/CardBackdrop.vue'
import { computed, ref, watch } from 'vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import UiSkeleton from '@/components/ui/UiSkeleton.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import UiPageSkeleton from '@/components/ui/UiPageSkeleton.vue'
import { useReady } from '@/composables/useReady'
import UiTable from '@/components/ui/UiTable.vue'
import type { TableColumn, TableSort } from '@/components/ui/types'
import { useActiveSeason } from '@/composables/useActiveSeason'
import { useHallOfChampions, useLeaderboardSeasons, usePlayerRanks, useSeasonLeaderboard, useStandings } from '@/composables/useStats'
import UiTabs from '@/components/ui/UiTabs.vue'
import UiPodium from '@/components/ui/UiPodium.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import RankBadge from '@/components/players/RankBadge.vue'
import { formatLeagueTime } from '@/lib/time'
import { ALWAYS_RANKED_MAPS, boardTeams, filterRows, formatKd, formatWinPct, minMapsToRank, playerLink, sortRows, splitRanked, type LeaderboardRow } from '@/lib/leaderboard'
import UiButton from '@/components/ui/UiButton.vue'
import UiModal from '@/components/ui/UiModal.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import { useLeaderboardHiding } from '@/composables/useStats'
import { useToast } from '@/composables/useToast'
import { useAuthStore } from '@/stores/auth'

const { season: active, loading: activeLoading } = useActiveSeason()
const { seasons, loading: seasonsLoading } = useLeaderboardSeasons()

// Default to the running season, else the newest one.
const seasonId = ref<string>('')
// Wait for both lists so the newest season can't win the race against the running one.
watch([active, seasons, activeLoading, seasonsLoading], () => {
  if (seasonId.value || activeLoading.value || seasonsLoading.value) return
  seasonId.value = active.value?.id ?? seasons.value[0]?.id ?? ''
}, { immediate: true })
const seasonName = computed(() => seasons.value.find((s) => s.id === seasonId.value)?.name)

const { rows, loading, error, reload } = useSeasonLeaderboard(seasonId)

// ---- Admin and Staff: hide a player from the leaderboards (every season, player of the week) ----
const auth = useAuthStore()
const toast = useToast()
const canHide = computed(() => auth.isAdmin)
const { hidden, hide, unhide } = useLeaderboardHiding(canHide)
const hideTarget = ref<LeaderboardRow | null>(null)
const hideOpen = ref(false)
const hideReason = ref('')
const hideBusy = ref(false)
function askHide(r: LeaderboardRow) {
  hideTarget.value = r
  hideReason.value = ''
  hideOpen.value = true
}
async function confirmHide() {
  const r = hideTarget.value
  if (!r || !hideReason.value.trim()) return
  hideBusy.value = true
  const res = await hide(r.player_key, hideReason.value.trim())
  hideBusy.value = false
  if (!res.ok) return toast.error(res.message)
  hideOpen.value = false
  openRow.value = null
  toast.success(`${r.name} is hidden from the leaderboards.`)
  await reload()
}
const unhideBusy = ref<string | null>(null)
async function doUnhide(key: string, name: string) {
  unhideBusy.value = key
  const res = await unhide(key)
  unhideBusy.value = null
  if (!res.ok) return toast.error(res.message)
  toast.success(`${name} is back on the leaderboards.`)
  await reload()
}

const team = ref<string>('all')
const search = ref('')
watch(seasonId, () => (team.value = 'all'))
const teamOptions = computed(() => [
  { value: 'all', label: 'All players' },
  { value: 'free', label: 'No team' },
  ...boardTeams(rows.value).map((t) => ({ value: t.id, label: `${t.tag} · ${t.name}` })),
])
// Default order: K/D, then kills. The table, the phone list and the podium share one sort.
const sort = ref<TableSort | null>({ key: 'kd', dir: 'desc' })
// Only players with enough maps are ranked (half the leader's maps, rounded up; 5+ always counts).
const minMaps = computed(() => minMapsToRank(rows.value))
const split = computed(() => splitRanked(filterRows(rows.value, { team: team.value || 'all', search: search.value }), minMaps.value))
const shown = computed(() => sortRows(split.value.ranked, sort.value))
const notRanked = computed(() => sortRows(split.value.unranked, { key: 'maps_played', dir: 'desc' }))
const incompleteCount = computed(() => shown.value.filter((r) => r.incomplete).length)

const columns: TableColumn[] = [
  { key: 'rank', label: '#', class: 'w-10 text-muted' },
  { key: 'name', label: 'Player', sortable: true, class: 'sticky left-0 z-10 bg-surface min-w-40' },
  { key: 'team_tag', label: 'Team', sortable: true },
  { key: 'maps_played', label: 'Maps Played', sortable: true, numeric: true },
  { key: 'kills', label: 'Kills', sortable: true, numeric: true },
  { key: 'deaths', label: 'Deaths', sortable: true, numeric: true },
  { key: 'kd', label: 'K/D', sortable: true, numeric: true },
  { key: 'win_pct', label: 'Win %', sortable: true, numeric: true },
]
const playerColumns = computed<TableColumn[]>(() =>
  canHide.value ? [...columns, { key: 'actions', label: 'Staff', class: 'w-20 text-right' }] : columns,
)
// Phones: K/D and Win % stay visible, the rest opens under the row.
const openRow = ref<string | null>(null)
const phoneSortOptions = [
  { value: 'kd', label: 'K/D' },
  { value: 'kills', label: 'Kills' },
  { value: 'win_pct', label: 'Win %' },
  { value: 'maps_played', label: 'Maps Played' },
  { value: 'deaths', label: 'Deaths' },
]
const phoneSort = computed({
  get: () => sort.value?.key ?? 'kd',
  set: (key: string) => (sort.value = { key, dir: 'desc' }),
})
const asRow = (r: unknown) => r as LeaderboardRow

type Tab = 'players' | 'teams' | 'champions'
const tab = ref<Tab>('players')
const tabs = [
  { value: 'players', label: 'Players' },
  { value: 'teams', label: 'Teams' },
  { value: 'champions', label: 'Hall of Champions' },
] as const

// ---- Podium: the top 3 by whatever the table is sorted by -------------------------
const statLabel: Record<string, string> = {
  kills: 'Kills', deaths: 'Deaths', kd: 'K/D', win_pct: 'Win %', maps_played: 'Maps Played',
}
// Sorting by name or team still ranks the podium by K/D.
const podiumKey = computed(() => (sort.value && statLabel[sort.value.key] ? sort.value.key : 'kd'))
function statValue(r: LeaderboardRow, key: string): string {
  if (key === 'kd') return formatKd(r.kd)
  if (key === 'win_pct') return formatWinPct(r.win_pct)
  return String(r[key] ?? 0)
}
const podiumRows = computed(() =>
  sortRows(shown.value.filter((r) => r.maps_played > 0), { key: podiumKey.value, dir: sort.value?.key === podiumKey.value ? sort.value.dir : 'desc' }).slice(0, 3),
)
const podium = computed(() =>
  podiumRows.value.map((r) => ({
    key: r.player_key,
    name: r.name,
    meta: r.team_tag ?? 'No team',
    to: playerLink(r) ?? undefined,
    card: r.calling_card ?? null,
    row: r,
  })),
)
const { ranks } = usePlayerRanks(() => podiumRows.value.flatMap((r) => (r.user_id ? [r.user_id] : [])))

// ---- Teams --------------------------------------------------------------------------
const { rows: standings, loading: standingsLoading } = useStandings(seasonId, null)
// The standings order (series win %, then the rule 5.5 tiebreaks): the same order that seeds the playoffs.
const teamRows = computed(() => [...standings.value].sort((a, b) => a.rank - b.rank))
type TeamRow = (typeof teamRows.value)[number]
const asTeam = (r: unknown) => r as TeamRow
const teamSort = ref<TableSort | null>(null)
const teamColumns: TableColumn[] = [
  { key: 'pos', label: '#', class: 'w-10 text-muted' },
  { key: 'name', label: 'Team', sortable: true, class: 'min-w-40' },
  { key: 'wins', label: 'Series', sortable: true, numeric: true },
  { key: 'maps_won', label: 'Maps', sortable: true, numeric: true },
  { key: 'map_diff', label: 'Map +/-', sortable: true, numeric: true },
  { key: 'win_pct', label: 'Win %', sortable: true, numeric: true },
]
const teamPodium = computed(() =>
  teamRows.value
    .filter((t) => t.played > 0)
    .slice(0, 3)
    .map((t) => ({ key: t.team_id, name: t.name, meta: `${t.wins}–${t.losses} · ${t.map_diff > 0 ? '+' : ''}${t.map_diff} maps`, to: `/teams/${t.team_id}`, row: t })),
)

// ---- Hall of Champions -------------------------------------------------------------
const { champions, loading: championsLoading } = useHallOfChampions()

const ready = useReady(
  () => activeLoading.value || seasonsLoading.value || loading.value || standingsLoading.value || championsLoading.value,
)
</script>

<template>
  <div>
    <PageHeader eyebrow="Leaderboard" title="Rankings across players and teams" :description="`${seasonName ?? 'This season'}, from confirmed results. Click a column to sort.`" :pending="!ready">
      <template v-if="ready && tab === 'players'" #actions>
        <div class="w-full sm:w-64">
          <UiInput v-model="search" label="Search players" type="search" placeholder="Name or team tag" autocomplete="off" />
        </div>
      </template>
    </PageHeader>
    <UiLoadGate :ready="ready" class="mx-auto max-w-7xl px-4 py-8 sm:px-6" label="Loading the leaderboard…">
      <template #skeleton>
        <div class="mb-6 flex gap-6 border-b border-line pb-3"><div v-for="n in 3" :key="n" class="skeleton h-4 w-20 rounded-sm" /></div>
        <div class="mb-6 grid grid-cols-3 items-end gap-3 sm:gap-4">
          <div class="skeleton h-40" /><div class="skeleton h-52" /><div class="skeleton h-36" />
        </div>
        <UiPageSkeleton variant="table" :count="8" />
      </template>
      <UiTabs v-model="tab" :tabs="tabs" label="Leaderboard sections" hash-sync>
      <template #default="{ active: section }">
      <div v-if="section === 'players'" class="flex flex-col gap-6">
      <div class="grid grid-cols-1 gap-4 sm:grid-cols-[repeat(2,minmax(0,16rem))]">
        <UiSelect
          v-if="seasons.length > 1"
          v-model="seasonId"
          label="Season"
          :options="seasons.map((s) => ({ value: s.id, label: s.name }))"
        />
        <UiSelect v-model="team" label="Show" :options="teamOptions" />
      </div>

      <UiSkeleton v-if="seasonsLoading || loading" :lines="10" />
      <UiEmptyState v-else-if="!seasonId" title="No season yet" description="The leaderboard fills in once matches are confirmed." />
      <p v-else-if="error" class="text-sm text-loss" role="alert">{{ error }}</p>
      <UiEmptyState v-else-if="rows.length === 0" title="No stats yet" description="Players appear here once a caster has entered stats for a confirmed match." />
      <template v-else>
        <UiPodium v-if="podium.length" :entries="podium" :label="`Top 3 by ${statLabel[podiumKey]}`">
          <template #corner="{ entry }">
            <RankBadge :rank="ranks[entry.key]?.rank" :exception-at="ranks[entry.key]?.exceptionAt" />
          </template>
          <template #media="{ entry }">
            <UiAvatar :src="entry.row.avatar_url" :name="entry.name" decorative />
          </template>
          <template #stat="{ entry, rank }">
            <p class="mt-4 flex items-baseline justify-between gap-2 border-t border-line pt-3">
              <span class="eyebrow text-faint">{{ statLabel[podiumKey] }}</span>
              <span class="tnum text-3xl font-bold" :class="rank === 1 ? 'text-text' : 'text-muted'">{{ statValue(entry.row, podiumKey) }}</span>
            </p>
            <p class="tnum mt-1 text-xs text-muted">{{ formatKd(entry.row.kd) }} K/D · {{ entry.row.maps_played }} maps</p>
          </template>
        </UiPodium>
        <!-- Phones: rank, player + team, K/D and Win %; tap a row for the rest. -->
        <div class="flex flex-col gap-3 sm:hidden">
          <UiSelect v-model="phoneSort" label="Sort by" :options="phoneSortOptions" />
          <ol class="chamfer relative divide-y divide-line border border-line bg-surface" :aria-label="`${seasonName ?? 'Season'} player leaderboard`">
            <li v-if="!shown.length" class="px-4 py-6 text-sm text-muted">No players match these filters.</li>
            <li v-for="(r, i) in shown" :key="r.player_key">
              <CardBackdrop :card="r.calling_card" still class="flex items-center gap-3 px-3 py-2.5">
                <span class="tnum w-6 shrink-0 font-heading text-base text-muted">{{ i + 1 }}</span>
                <span class="min-w-0 flex-1">
                  <RouterLink v-if="playerLink(r)" :to="playerLink(r)!" class="block truncate font-medium link-hover">{{ r.name }}</RouterLink>
                  <span v-else class="block truncate font-medium">{{ r.name }}</span>
                  <span class="block truncate text-xs text-muted">{{ r.team_tag ?? 'No team' }}<template v-if="r.incomplete"> · Incomplete data</template></span>
                </span>
                <span class="text-right">
                  <span class="tnum block font-semibold">{{ formatKd(r.kd) }}</span>
                  <span class="eyebrow block text-faint">K/D</span>
                </span>
                <span class="w-14 text-right">
                  <span class="tnum block font-semibold">{{ formatWinPct(r.win_pct) }}</span>
                  <span class="eyebrow block text-faint">Win</span>
                </span>
                <button
                  type="button"
                  class="flex size-9 shrink-0 items-center justify-center text-muted hover:text-text focus-visible:outline-2 focus-visible:outline-accent"
                  :aria-expanded="openRow === r.player_key"
                  :aria-controls="`lb-more-${i}`"
                  :aria-label="`More stats for ${r.name}`"
                  @click="openRow = openRow === r.player_key ? null : r.player_key"
                >
                  <span aria-hidden="true" class="transition-transform" :class="openRow === r.player_key ? 'rotate-180' : ''">▾</span>
                </button>
              </CardBackdrop>
              <dl v-if="openRow === r.player_key" :id="`lb-more-${i}`" class="grid grid-cols-3 gap-2 border-t border-line bg-surface-2 px-3 py-2.5 text-sm">
                <div><dt class="eyebrow text-faint">Maps Played</dt><dd class="tnum font-semibold">{{ r.maps_played }}</dd></div>
                <div><dt class="eyebrow text-faint">Kills</dt><dd class="tnum font-semibold">{{ r.kills }}</dd></div>
                <div><dt class="eyebrow text-faint">Deaths</dt><dd class="tnum font-semibold">{{ r.deaths }}</dd></div>
                <div v-if="r.team_id" class="col-span-3">
                  <dt class="sr-only">Team</dt>
                  <dd><RouterLink :to="`/teams/${r.team_id}`" class="link text-xs">{{ r.team_name }}</RouterLink></dd>
                </div>
                <p v-if="r.incomplete && r.incomplete_reason" class="col-span-3 text-xs text-muted">{{ r.incomplete_reason }}</p>
                <div v-if="canHide" class="col-span-3">
                  <UiButton size="sm" variant="ghost" @click="askHide(r)">Hide from leaderboards</UiButton>
                </div>
              </dl>
            </li>
          </ol>
        </div>
        <div class="hidden sm:block">
        <UiTable v-model:sort="sort" :columns="playerColumns" :rows="shown" row-key="player_key" :caption="`${seasonName ?? 'Season'} player leaderboard`">
          <template #cell-rank="{ index }"><span class="font-heading text-base">{{ index + 1 }}</span></template>
          <template #cell-name="{ row }">
            <CardBackdrop :card="asRow(row).calling_card" still class="-mx-2 -my-1 flex max-w-80 items-center gap-2.5 px-2 py-1">
              <UiAvatar :src="asRow(row).avatar_url" :name="asRow(row).name" size="xs" decorative />
              <span class="min-w-0">
                <RouterLink v-if="playerLink(asRow(row))" :to="playerLink(asRow(row))!" class="block truncate font-medium link-hover">
                  {{ asRow(row).name }}
                </RouterLink>
                <span v-else class="block truncate font-medium">{{ asRow(row).name }}</span>
                <span
                  v-if="asRow(row).incomplete"
                  class="mt-0.5 inline-flex items-center gap-1 border border-line-strong px-1.5 text-[0.65rem] font-semibold tracking-wide text-muted uppercase"
                  :title="asRow(row).incomplete_reason ?? undefined"
                >
                  Incomplete data<span class="sr-only">: {{ asRow(row).incomplete_reason }}</span>
                </span>
              </span>
            </CardBackdrop>
          </template>
          <template #cell-team_tag="{ row }">
            <RouterLink v-if="asRow(row).team_id" :to="`/teams/${asRow(row).team_id}`" class="font-medium link">
              {{ asRow(row).team_tag }}<span class="sr-only"> ({{ asRow(row).team_name }})</span>
            </RouterLink>
            <span v-else class="text-muted">No team</span>
          </template>
          <template #cell-kills="{ row }"><span class="font-semibold text-text">{{ asRow(row).kills }}</span></template>
          <template #cell-kd="{ row }"><span class="font-semibold">{{ formatKd(asRow(row).kd) }}</span></template>
          <template #cell-win_pct="{ row }">{{ formatWinPct(asRow(row).win_pct) }}</template>
          <template #cell-actions="{ row }">
            <UiButton size="sm" variant="ghost" :aria-label="`Hide ${asRow(row).name} from the leaderboards`" @click="askHide(asRow(row))">Hide</UiButton>
          </template>
          <template #empty>No players match these filters.</template>
        </UiTable>
        </div>
        <details v-if="notRanked.length" class="chamfer group relative border border-line bg-surface">
          <summary class="flex cursor-pointer list-none items-center justify-between gap-3 px-4 py-3">
            <span>
              <span class="eyebrow-line text-muted">Not ranked yet ({{ notRanked.length }})</span>
              <span class="mt-1 block text-xs text-muted">Fewer than {{ minMaps }} {{ minMaps === 1 ? 'map' : 'maps' }} played this season.</span>
            </span>
            <span aria-hidden="true" class="text-muted transition-transform group-open:rotate-180">▾</span>
          </summary>
          <ul class="divide-y divide-line border-t border-line">
            <li v-for="r in notRanked" :key="r.player_key" class="flex items-center gap-3 px-4 py-2.5 text-sm">
              <span class="min-w-0 flex-1">
                <RouterLink v-if="playerLink(r)" :to="playerLink(r)!" class="block truncate font-medium link-hover">{{ r.name }}</RouterLink>
                <span v-else class="block truncate font-medium">{{ r.name }}</span>
                <span class="block truncate text-xs text-muted">{{ r.team_tag ?? 'No team' }}</span>
              </span>
              <span class="tnum text-xs text-muted">{{ r.maps_played }} {{ r.maps_played === 1 ? 'map' : 'maps' }} · {{ r.kills }}–{{ r.deaths }} · {{ formatKd(r.kd) }} K/D</span>
            </li>
          </ul>
        </details>
        <p class="text-xs text-muted">
          Everyone with {{ minMaps }}+ {{ minMaps === 1 ? 'map' : 'maps' }} is ranked ({{ shown.length }} {{ shown.length === 1 ? 'player' : 'players' }}):
          the bar is half the most maps anyone has played this season, rounded up, and never more than {{ ALWAYS_RANKED_MAPS }}.
          <template v-if="incompleteCount">
            <span class="font-semibold text-text">Incomplete data</span> means some of a player's numbers are missing or still being checked;
            hover it for the reason. Their totals cover the maps we have.
          </template>
          Stats are entered by the league's casters and count once a result is confirmed. K/D with no deaths is shown as kills;
          Win % is maps their team won out of maps they played. Team is the team they played the most maps for.
        </p>
      </template>

      <section v-if="canHide && hidden.length" aria-labelledby="lb-hidden-title" class="flex flex-col gap-3">
        <h2 id="lb-hidden-title" class="eyebrow-line text-muted">Hidden from leaderboards ({{ hidden.length }})</h2>
        <p class="text-xs text-muted">Only Admins and Staff see this list. Hidden players are left off every season's leaderboard and player of the week; their match, team and player pages keep their stats.</p>
        <ul class="chamfer relative divide-y divide-line border border-line bg-surface">
          <li v-for="h in hidden" :key="h.player_key" class="flex flex-wrap items-center gap-x-4 gap-y-2 px-4 py-3">
            <div class="min-w-0 flex-1">
              <p class="truncate font-medium">{{ h.name }}</p>
              <p class="text-xs text-muted">{{ h.reason }} · {{ h.hidden_by_name ? `hidden by ${h.hidden_by_name}, ` : '' }}{{ formatLeagueTime(h.hidden_at) }}</p>
            </div>
            <UiButton size="sm" variant="secondary" :loading="unhideBusy === h.player_key" @click="doUnhide(h.player_key, h.name)">Unhide</UiButton>
          </li>
        </ul>
      </section>
      </div>

      <!-- Teams -->
      <div v-else-if="section === 'teams'" class="flex flex-col gap-6">
        <UiSkeleton v-if="standingsLoading" :lines="8" />
        <UiEmptyState v-else-if="!teamRows.length" title="No teams yet" description="Team rankings fill in once teams are approved." />
        <template v-else>
          <UiPodium v-if="teamPodium.length" :entries="teamPodium" label="Top 3 teams">
            <template #media="{ entry }">
              <TeamLogo :tag="entry.row.tag" :logo-url="entry.row.logo_url" size="lg" decorative />
            </template>
          </UiPodium>
          <UiTable v-model:sort="teamSort" :columns="teamColumns" :rows="teamRows" row-key="team_id" caption="Team rankings" sort-rows>
            <template #cell-pos="{ index }"><span class="font-heading text-base">{{ index + 1 }}</span></template>
            <template #cell-name="{ row }">
              <span class="flex items-center gap-2.5">
                <TeamLogo :tag="asTeam(row).tag" :logo-url="asTeam(row).logo_url" size="sm" decorative />
                <RouterLink :to="`/teams/${asTeam(row).team_id}`" class="truncate font-medium link-hover">{{ asTeam(row).name }}</RouterLink>
              </span>
            </template>
            <template #cell-wins="{ row }"><span class="font-semibold">{{ asTeam(row).wins }}–{{ asTeam(row).losses }}</span></template>
            <template #cell-maps_won="{ row }">{{ asTeam(row).maps_won }}–{{ asTeam(row).maps_lost }}</template>
            <template #cell-map_diff="{ row }">
              <span :class="asTeam(row).map_diff > 0 ? 'text-win' : asTeam(row).map_diff < 0 ? 'text-loss' : ''">{{ asTeam(row).map_diff > 0 ? '+' : '' }}{{ asTeam(row).map_diff }}</span>
            </template>
            <template #cell-win_pct="{ row }">{{ asTeam(row).win_pct }}%</template>
          </UiTable>
          <p class="text-xs text-muted">Regular season only. Ranked by series win % (series won out of series played), then map differential: the same order that seeds the playoffs. Forfeits count: a win (2–0) for the other team and a loss (0–2) for the team that forfeited.</p>
        </template>
      </div>

      <!-- Hall of Champions -->
      <div v-else-if="section === 'champions'">
        <UiSkeleton v-if="championsLoading" :lines="6" />
        <UiEmptyState
          v-else-if="!champions.length"
          title="No champions yet"
          :description="`${seasons[seasons.length - 1]?.name ?? 'Season 1'}'s champion will be crowned here.`"
        />
        <ul v-else class="grid grid-cols-1 gap-4 md:grid-cols-2">
          <li
            v-for="c in champions"
            :key="`${c.season_id}-${c.team_id}`"
            class="chamfer card-accent texture-crack relative border border-line bg-surface p-6 [--card-accent:var(--color-text)] [--chamfer-line:rgb(236_231_222/0.35)]"
          >
            <p class="eyebrow-line text-faint">{{ c.season_name }}</p>
            <div class="mt-4 flex items-center gap-4">
              <TeamLogo :tag="c.team_tag" :logo-url="c.logo_url" size="xl" decorative />
              <div class="min-w-0">
                <RouterLink :to="`/teams/${c.team_id}`" class="block truncate font-heading text-3xl link-hover">{{ c.team_name }}</RouterLink>
                <p class="tnum text-sm text-muted">
                  Beat {{ c.opponent_tag }} <span class="font-heading text-text">{{ c.champion_series }}–{{ c.opponent_series }}</span> ·
                  {{ formatLeagueTime(c.final_at) }}
                </p>
              </div>
            </div>
            <ul v-if="c.starters.length" class="mt-4 flex flex-wrap gap-2" aria-label="Starters in the final">
              <li v-for="p in c.starters" :key="p" class="border border-line bg-chip px-3 py-1 text-sm text-text">{{ p }}</li>
            </ul>
          </li>
        </ul>
      </div>
      </template>
      </UiTabs>
    </UiLoadGate>

    <UiModal v-if="canHide" v-model="hideOpen" :title="hideTarget ? `Hide ${hideTarget.name}` : 'Hide player'" size="sm">
      <form class="flex flex-col gap-4" @submit.prevent="confirmHide">
        <p class="text-sm text-muted">
          They're left off every season's leaderboard and player of the week. Their match, team and player pages keep their stats.
          You can unhide them at the bottom of this page.
        </p>
        <UiInput v-model="hideReason" label="Reason (shown in the public audit log)" placeholder="e.g. Left the league" hint="Required, up to 300 characters." required />
        <PublicLogNotice />
        <div class="flex justify-end gap-2">
          <UiButton variant="ghost" @click="hideOpen = false">Cancel</UiButton>
          <UiButton type="submit" variant="danger" :loading="hideBusy" :disabled="!hideReason.trim()">Hide</UiButton>
        </div>
      </form>
    </UiModal>
  </div>
</template>
