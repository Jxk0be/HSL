<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import { tabFromHash } from '@/components/ui/tabsHash'
import PageHeader from '@/components/layout/PageHeader.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import { useReady } from '@/composables/useReady'
import type { TableSort } from '@/components/ui/types'
import { useActiveSeason } from '@/composables/useActiveSeason'
import { useAwardWinners } from '@/composables/useAwards'
import { winnersByAward } from '@/lib/awards'
import { shortGamertag } from '@/lib/players'
import { useDivisions, useHallOfChampions, useLeaderboardSeasons, useSeasonLeaderboard, useStandings } from '@/composables/useStats'
import { useTeamList } from '@/composables/useTeams'
import UiTabs from '@/components/ui/UiTabs.vue'
import UiPodium from '@/components/ui/UiPodium.vue'
import ChampionCard from '@/components/stats/ChampionCard.vue'
import LeaderboardTable from '@/components/stats/LeaderboardTable.vue'
import PodiumPlayer from '@/components/stats/PodiumPlayer.vue'
import PodiumTeam from '@/components/stats/PodiumTeam.vue'
import StandingsTable from '@/components/stats/StandingsTable.vue'
import { Search } from 'lucide-vue-next'
import { formatLeagueTime } from '@/lib/time'
import { ALWAYS_RANKED_MAPS, boardTeams, filterRows, firstRows, formatKd, minMapsToRank, playerLink, rankMap, sortRows, splitRanked, STATS, statOf, statText, type LeaderboardRow, type StatKey } from '@/lib/leaderboard'
import UiButton from '@/components/ui/UiButton.vue'
import UiModal from '@/components/ui/UiModal.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import { useLeaderboardHiding, type StatStage } from '@/composables/useStats'
import { useToast } from '@/composables/useToast'
import { useAuthStore } from '@/stores/auth'

const { season: active, loading: activeLoading } = useActiveSeason()
const { seasons, loading: seasonsLoading } = useLeaderboardSeasons()

// Default to the running season, else the newest one.
const seasonId = ref<string>('')
// Without a running season it takes the season list too, so wait until both are known.
watch([active, seasons, activeLoading, seasonsLoading], () => {
  if (seasonId.value || activeLoading.value || (!active.value && seasonsLoading.value)) return
  seasonId.value = active.value?.id ?? seasons.value[0]?.id ?? ''
}, { immediate: true })
const seasonName = computed(() => seasons.value.find((s) => s.id === seasonId.value)?.name)

// Regular season and playoffs are separate boards: playoff stats never count toward the regular season.
const regular = useSeasonLeaderboard(seasonId)
const playoff = useSeasonLeaderboard(seasonId, 'playoff')
const stage = ref<StatStage>('regular')
const stageTabs = computed(() =>
  playoff.rows.value.length
    ? [{ value: 'regular' as const, label: 'Regular season' }, { value: 'playoff' as const, label: 'Playoffs' }]
    : [{ value: 'regular' as const, label: 'Regular season' }],
)
watch(() => playoff.rows.value.length, (n) => {
  if (!n) stage.value = 'regular'
})
const stageRows = computed(() => (stage.value === 'playoff' ? playoff.rows.value : regular.rows.value))

// Season 2 on: each division is its own board (ranks, podium and the maps bar are worked out within it).
// With one division nothing changes. A player's division is their team's.
const { divisions, multi, loading: divisionsLoading } = useDivisions(seasonId)
const { teams: seasonTeams, loading: seasonTeamsLoading } = useTeamList(seasonId)
const division = ref('')
watch(seasonId, () => (division.value = ''))
const teamDivision = computed(() => new Map(seasonTeams.value.map((t) => [t.id, t.divisionId])))
const divisionTabs = computed(() => [{ value: '', label: 'All divisions' }, ...divisions.value.map((d) => ({ value: d.id, label: d.name }))])
const rows = computed(() =>
  multi.value && division.value
    ? stageRows.value.filter((r) => r.team_id && teamDivision.value.get(r.team_id) === division.value)
    : stageRows.value,
)
const loading = computed(() => regular.loading.value || playoff.loading.value)
const error = computed(() => regular.error.value ?? playoff.error.value)
const hasAnyRows = computed(() => regular.rows.value.length > 0 || playoff.rows.value.length > 0)
const stageWord = computed(() => (stage.value === 'playoff' ? 'the playoffs' : 'this season'))
async function reload() {
  await Promise.all([regular.reload(), playoff.reload()])
}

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
watch([seasonId, stage], () => (team.value = 'all'))
const teamOptions = computed(() => [
  { value: 'all', label: 'All players' },
  { value: 'free', label: 'No team' },
  ...boardTeams(rows.value).map((t) => ({ value: t.id, label: `${t.tag} · ${t.name}` })),
])
// Default order: K/D, then kills. The table and the stat pills share one sort.
const sort = ref<TableSort>({ key: 'kd', dir: 'desc' })
// Only players with enough maps are ranked (half the leader's maps, rounded up; 5+ always counts).
const minMaps = computed(() => minMapsToRank(rows.value))
const split = computed(() => splitRanked(filterRows(rows.value, { team: team.value || 'all', search: search.value }), minMaps.value))
const shown = computed(() => sortRows(split.value.ranked, sort.value))
const notRanked = computed(() => sortRows(split.value.unranked, { key: 'maps_played', dir: 'desc' }))
const incompleteCount = computed(() => shown.value.filter((r) => r.incomplete).length)

// The stat the board is ranked by: the pills, or a click on that column.
const stat = computed<StatKey>({
  get: () => statOf(sort.value.key),
  set: (key) => (sort.value = { key, dir: 'desc' }),
})
const statLabel = computed(() => STATS.find((s) => s.value === stat.value)!.label)
// Ranks and the podium are for the whole season; a filter only narrows the list.
const allRanked = computed(() => splitRanked(rows.value, minMaps.value).ranked)
const ranks = computed(() => rankMap(allRanked.value, stat.value))
const filtering = computed(() => Boolean(search.value.trim()) || (team.value !== 'all' && team.value !== ''))
const podium = computed(() =>
  filtering.value ? [] : sortRows(allRanked.value, { key: stat.value, dir: 'desc' }).slice(0, 3).map((row) => ({ key: row.player_key, row })),
)
// The list opens with 20 players, plus your own row; a filter shows everyone it finds.
const FIRST = 20
const showAll = ref(false)
const me = computed(() => auth.user?.id ?? null)
const listed = computed(() => (showAll.value || filtering.value ? shown.value : firstRows(shown.value, FIRST, me.value)))

type Tab = 'players' | 'teams' | 'champions'
const tabs = [
  { value: 'players', label: 'Players' },
  { value: 'teams', label: 'Teams' },
  { value: 'champions', label: 'Hall of Champions' },
] as const
// UiTabs keeps the hash in step later; reading it here means the page loads for the tab that opens.
const tab = ref<Tab>(tabFromHash(useRoute().hash, tabs.map((t) => t.value)) ?? 'players')

// ---- Teams --------------------------------------------------------------------------
// Team rankings are per division once there are two (a league-wide order would mix them).
const teamTabs = computed(() => divisions.value.map((d) => ({ value: d.id, label: d.name })))
const teamDivisionId = computed(() => (multi.value ? division.value || divisions.value[0]?.id || null : null))
const { rows: standings, loading: standingsLoading } = useStandings(seasonId, teamDivisionId)
// The standings order (series win %, then the rule 5.5 tiebreaks): the same order that seeds the playoffs.
const teamRows = computed(() => [...standings.value].sort((a, b) => a.rank - b.rank))
const teamPodium = computed(() => teamRows.value.filter((t) => t.played > 0).slice(0, 3).map((row) => ({ key: row.team_id, row })))
const playoffTeams = computed(() => (active.value?.id === seasonId.value ? active.value.playoff_teams : 0))

// ---- Hall of Champions -------------------------------------------------------------
const { champions, loading: championsLoading } = useHallOfChampions()
const several = (seasonId: string) => champions.value.filter((c) => c.season_id === seasonId).length > 1
const { winners: awardWinners } = useAwardWinners()
const awardsOf = (season: string) => winnersByAward(awardWinners.value.filter((w) => w.season_id === season))

// Only what the open tab shows: the other tabs have their own loaders.
const tabLoading = computed(() => {
  if (tab.value === 'champions') return championsLoading.value
  if (tab.value === 'teams') return divisionsLoading.value || standingsLoading.value
  return loading.value || divisionsLoading.value || (multi.value && seasonTeamsLoading.value)
})
const ready = useReady(() => activeLoading.value || seasonsLoading.value || tabLoading.value)
</script>

<template>
  <div>
    <PageHeader compact eyebrow="League" title="Leaderboard" :description="`${seasonName ?? 'This season'}, from confirmed results.`" :pending="!ready">
      <template v-if="seasons.length > 1 && tab !== 'champions'" #actions>
        <div class="w-full sm:w-56">
          <UiSelect v-model="seasonId" label="Season" hide-label :options="seasons.map((s) => ({ value: s.id, label: s.name }))" />
        </div>
      </template>
    </PageHeader>
    <UiLoadGate :ready="ready" class="mx-auto max-w-7xl px-4 py-5 sm:px-6" label="Loading the leaderboard…">
      <UiTabs v-model="tab" :tabs="tabs" label="Leaderboard sections" hash-sync>
      <template #default="{ active: section }">
      <div v-if="section === 'players'" class="flex flex-col gap-6">
      <UiLoader v-if="seasonsLoading || loading" size="panel" />
      <UiEmptyState v-else-if="!seasonId" title="No season yet" description="The leaderboard fills in once matches are confirmed." />
      <p v-else-if="error" class="text-sm text-loss" role="alert">{{ error }}</p>
      <UiEmptyState v-else-if="!hasAnyRows" title="No stats yet" description="Players appear here once a caster has entered stats for a confirmed match." />
      <UiTabs v-else v-model="stage" :tabs="stageTabs" label="Regular season or playoffs" variant="pill" hide-single>
      <p v-if="!rows.length" class="chamfer relative border border-line bg-surface px-4 py-6 text-sm text-muted">No regular-season stats yet.</p>
      <div v-else class="flex flex-col gap-6">
        <UiTabs v-if="multi" v-model="division" :tabs="divisionTabs" label="Division" variant="pill" />
        <UiPodium v-if="podium.length" :entries="podium" :label="`Top 3 by ${statLabel}`">
          <template #default="{ entry, rank }">
            <PodiumPlayer :row="entry.row" :rank="rank" :label="statLabel" :value="statText(entry.row, stat)" />
          </template>
        </UiPodium>

        <div class="flex flex-col gap-3">
          <div class="grid grid-cols-1 gap-3 sm:grid-cols-[1fr_15rem]" role="search">
            <UiInput v-model="search" label="Search players" hide-label type="search" placeholder="Name or team tag" autocomplete="off">
              <template #prefix><Search class="size-4" aria-hidden="true" /></template>
            </UiInput>
            <UiSelect v-model="team" label="Team" hide-label :options="teamOptions" />
          </div>
          <UiTabs v-model="stat" :tabs="STATS" label="Rank players by" variant="pill">
            <p v-if="!shown.length" class="chamfer relative border border-line bg-surface px-4 py-6 text-sm text-muted">No ranked players match.</p>
            <template v-else>
              <LeaderboardTable
                v-model:sort="sort"
                :rows="listed"
                :ranks="ranks"
                :stat="stat"
                :caption="`${seasonName ?? 'Season'} ${stage === 'playoff' ? 'playoff' : 'regular-season'} player leaderboard`"
                :me="me"
                :can-hide="canHide"
                @hide="askHide"
              />
              <UiButton v-if="!filtering && shown.length > FIRST" variant="secondary" block class="mt-3" @click="showAll = !showAll">
                {{ showAll ? 'Show fewer' : `Show all ${shown.length} players` }}
              </UiButton>
            </template>
          </UiTabs>
        </div>
        <details v-if="notRanked.length" class="chamfer group relative border border-line bg-surface">
          <summary class="flex cursor-pointer list-none items-center justify-between gap-3 px-4 py-3">
            <span>
              <span class="font-heading text-lg">Not ranked yet ({{ notRanked.length }})</span>
              <span class="mt-1 block text-xs text-muted">Fewer than {{ minMaps }} {{ minMaps === 1 ? 'map' : 'maps' }} played in {{ stageWord }}.</span>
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
        <p class="text-sm text-muted">
          You're ranked once you've played {{ minMaps }} {{ minMaps === 1 ? 'map' : 'maps' }} (half the most anyone has played in {{ stageWord }}, never more than {{ ALWAYS_RANKED_MAPS }}).
          Win % is maps won out of maps played. Stats come from the league's casters and count once a result is confirmed.
          <template v-if="stage === 'playoff'">Playoff stats are kept apart and never count toward the regular season.</template>
          <template v-else-if="stageTabs.length > 1">Regular season only: playoff stats have their own board.</template>
          <template v-if="incompleteCount"><span class="font-semibold text-text">Incomplete data</span> means some of a player's maps are missing or being checked.</template>
        </p>
      </div>
      </UiTabs>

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
        <UiLoader v-if="standingsLoading" size="panel" />
        <UiEmptyState v-else-if="!teamRows.length" title="No teams yet" description="Team rankings fill in once teams are approved." />
        <template v-else>
          <UiTabs
            v-if="multi"
            :model-value="teamDivisionId ?? ''"
            :tabs="teamTabs"
            label="Division"
            variant="pill"
            @update:model-value="(v: string) => (division = v)"
          />
          <UiPodium v-if="teamPodium.length" :entries="teamPodium" label="Top 3 teams">
            <template #default="{ entry, rank }"><PodiumTeam :row="entry.row" :rank="rank" /></template>
          </UiPodium>
          <StandingsTable :rows="teamRows" :cutoff="playoffTeams < teamRows.length ? playoffTeams : 0" :caption="`${seasonName ?? 'Season'} team rankings`" />
          <p class="text-sm text-muted">Regular season only, in the same order as the standings: series win %, then map differential. A forfeit counts as a 2–0 loss.</p>
        </template>
      </div>

      <!-- Hall of Champions -->
      <div v-else-if="section === 'champions'">
        <UiLoader v-if="championsLoading" size="panel" />
        <UiEmptyState
          v-else-if="!champions.length"
          title="No champions yet"
          :description="`${seasons[seasons.length - 1]?.name ?? 'Season 1'}'s champion will be crowned here.`"
        >
          <UiButton to="/playoffs" variant="secondary">Playoffs</UiButton>
        </UiEmptyState>
        <!-- Newest champion across the page, earlier ones below; a season's division champions side by side. -->
        <ul v-else class="grid grid-cols-1 gap-3 md:grid-cols-2">
          <li v-for="(c, i) in champions" :key="`${c.season_id}-${c.team_id}`" class="min-w-0" :class="i === 0 && !several(c.season_id) ? 'md:col-span-2' : ''">
            <ChampionCard :champion="c" :featured="i === 0 && !several(c.season_id)" :division="several(c.season_id)" />
            <dl v-if="awardsOf(c.season_id).length && c.season_id !== champions[i - 1]?.season_id" class="mt-3 flex flex-wrap gap-x-6 gap-y-2 text-sm">
              <div v-for="a in awardsOf(c.season_id)" :key="a.key" class="min-w-0">
                <dt class="text-xs text-muted">{{ a.label }}</dt>
                <dd class="font-semibold">{{ a.winners.map((w) => shortGamertag(w.name)).join(', ') }}</dd>
              </div>
            </dl>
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
