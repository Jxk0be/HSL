<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import PageHeader from '@/components/layout/PageHeader.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import UiSortHeader from '@/components/ui/UiSortHeader.vue'
import UiStatTile from '@/components/ui/UiStatTile.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import AnalysisKdChart from '@/components/admin/analysis/AnalysisKdChart.vue'
import AnalysisTierBadge from '@/components/admin/analysis/AnalysisTierBadge.vue'
import { usePlayerAnalysis, usePlayerCareer } from '@/composables/useAnalysis'
import { useReady } from '@/composables/useReady'
import { formatKd, kd, percent } from '@/lib/playerStats'
import { slotName } from '@/lib/bracket'
import { weekLabel } from '@/lib/preseason'
import { kdValue, sortRows, type SortState } from '@/lib/tableSort'
import {
  breakdownBy,
  forSeason,
  matchLines,
  recordsOf,
  seasonRows,
  signed,
  teamHistory,
  totalsOf,
  weekPoints,
  type CareerTeam,
} from '@/lib/analysis'

/** Control center → Analysis → one player: career, per season, trends, records, history and the suggested tier. */
const route = useRoute()
const key = computed(() => String(route.params.playerKey ?? ''))
const seasonId = ref('')
watch(key, () => (seasonId.value = ''))

const { career, loading, error } = usePlayerCareer(key)
// The whole table for the same scope: the tier compares this player against everyone else.
const table = usePlayerAnalysis(() => seasonId.value || null)
const ready = useReady(() => loading.value || table.loading.value)

const c = computed(() => career.value)
const seasonOptions = computed(() => [
  { value: '', label: 'All-time' },
  ...(c.value?.seasons ?? []).filter((s) => c.value?.lines.some((l) => l.season_id === s.id)).map((s) => ({ value: s.id, label: s.name })),
])
const scope = computed(() => (c.value ? forSeason(c.value, seasonId.value || null) : { lines: [], matches: [] }))
const totals = computed(() => totalsOf(scope.value.lines, scope.value.matches))
const seasons = computed(() => (c.value ? seasonRows(c.value) : []))
const shownSeasons = computed(() => (seasonId.value ? seasons.value.filter((s) => s.season.id === seasonId.value) : seasons.value))
const seasonPoints = computed(() => seasons.value.filter((s) => s.maps).map((s) => ({ label: s.season.name, kills: s.kills, deaths: s.deaths, maps: s.maps })))
const weeks = computed(() => weekPoints(scope.value.lines, c.value?.seasons ?? []))
const modes = computed(() => breakdownBy(scope.value.lines, 'mode'))
const maps = computed(() => breakdownBy(scope.value.lines, 'map'))
type BreakdownRow = (typeof modes.value)[number]
// One sort per table (By mode, By map).
const groupSort = ref<Record<string, SortState | null>>({})
const breakdownGetters = {
  name: (b: BreakdownRow) => b.name,
  maps: (b: BreakdownRow) => b.maps,
  kills: (b: BreakdownRow) => b.kills,
  kd: (b: BreakdownRow) => kdValue(b.kills, b.deaths),
  win: (b: BreakdownRow) => (b.maps ? b.wins / b.maps : null),
}
const sortedBreakdown = (title: string, rows: BreakdownRow[]) => sortRows(rows, groupSort.value[title] ?? null, breakdownGetters)
const records = computed(() => recordsOf(scope.value.lines, scope.value.matches))
const history = computed(() => (c.value ? teamHistory(c.value).filter((h) => !seasonId.value || h.season.id === seasonId.value) : []))
const matches = computed(() => matchLines(scope.value.lines, scope.value.matches))
const titles = computed(() => shownSeasons.value.filter((s) => s.season.champion))
const assessment = computed(() => table.assessments.value.get(key.value))

const teamById = computed(() => new Map((c.value?.teams ?? []).map((t) => [t.id, t])))
const team = (id: string | null | undefined): CareerTeam | undefined => (id ? teamById.value.get(id) : undefined)
const kindNote = computed(() => {
  const k = c.value?.player.kind
  return k === 'member' ? 'In the Discord server, not signed in to the site yet' : k === 'imported' ? 'Imported from the old site, not claimed yet' : k === 'other' ? 'No account' : null
})
const otherNames = computed(() => (c.value?.player.aliases ?? []).filter((a) => a !== c.value?.player.name))
const roleText = (r: { role: string | null; is_captain: boolean; is_co_captain: boolean; is_emergency: boolean; source: string; left_at: string | null }) =>
  [
    r.is_captain ? 'Captain' : r.is_co_captain ? 'Co-captain' : null,
    r.is_emergency ? 'Emergency sub' : r.role === 'starter' ? 'Starter' : r.role === 'sub' ? 'Sub' : r.role === 'manager' ? 'Manager' : null,
    r.source === 'import' ? 'from the import' : null,
    r.left_at ? 'left' : null,
  ].filter(Boolean).join(' · ')
const changeClass = (n: number | null) => (n == null || n === 0 ? 'text-muted' : n > 0 ? 'text-win' : 'text-loss')
</script>

<template>
  <div>
    <PageHeader compact eyebrow="Control center · Player Analysis" :title="c?.player.name ?? 'Player'">
      <template #actions>
        <RouterLink to="/admin/analysis" class="link text-sm">← All players</RouterLink>
      </template>
    </PageHeader>
    <div class="mx-auto flex max-w-7xl flex-col gap-6 px-4 py-6 sm:px-6">
      <UiLoadGate :ready="ready">
        <p v-if="error" class="text-sm text-loss" role="alert">{{ error }}</p>
        <UiEmptyState v-else-if="!c" title="No stats for this player" description="They have no counted map, or the link is out of date." />
        <div v-else class="flex flex-col gap-8">
          <!-- Who -->
          <section class="chamfer relative flex flex-col gap-4 border border-line bg-surface p-4 sm:flex-row sm:items-center">
            <UiAvatar :src="c.player.avatar_url" :name="c.player.name" size="lg" decorative />
            <div class="min-w-0 flex-1">
              <p class="truncate font-heading text-2xl">{{ c.player.name }}</p>
              <p class="text-sm text-muted">
                <template v-if="c.player.activision_id && c.player.activision_id !== c.player.name">{{ c.player.activision_id }} · </template>
                <template v-if="c.player.discord_username">Discord {{ c.player.discord_username }}</template>
              </p>
              <p v-if="otherNames.length" class="text-xs text-muted">Also seen as {{ otherNames.join(', ') }}</p>
              <p v-if="kindNote" class="text-xs text-muted">{{ kindNote }}</p>
              <p v-if="c.player.hidden_reason" class="mt-1 text-xs text-muted">
                <UiBadge variant="outline">Hidden from leaderboards</UiBadge> {{ c.player.hidden_reason }}
              </p>
            </div>
            <div class="flex flex-col gap-2 sm:w-56">
              <UiSelect v-model="seasonId" label="Season" :options="seasonOptions" />
              <RouterLink v-if="c.player.user_id" :to="`/players/${c.player.user_id}`" class="link text-xs">Public player page</RouterLink>
            </div>
          </section>

          <!-- Suggested tier -->
          <section aria-labelledby="an-tier" class="chamfer card-accent relative flex flex-col gap-3 border border-line bg-surface p-4 texture-crack">
            <div class="flex flex-wrap items-center gap-3">
              <h2 id="an-tier" class="eyebrow-line text-muted">Suggested tier</h2>
              <AnalysisTierBadge :assessment="assessment" />
              <span v-if="assessment?.rank" class="tnum text-xs whitespace-normal text-muted">#{{ assessment.rank }} of {{ assessment.rankedOf }} by score ({{ assessment.score }}/100)</span>
            </div>
            <template v-if="assessment">
              <p class="text-lg font-semibold">{{ assessment.suggestion }}</p>
              <ul class="flex list-disc flex-col gap-1 pl-5 text-sm text-muted marker:text-accent">
                <li v-for="r in assessment.reasons" :key="r">{{ r }}</li>
              </ul>
            </template>
            <p v-else class="text-sm text-muted">No stats in this season.</p>
            <p class="text-xs text-faint">Advice for staff, not a ruling. Tiers describe skill only; divisions go by rank.</p>
          </section>

          <!-- Totals -->
          <section aria-labelledby="an-totals" class="flex flex-col gap-3">
            <h2 id="an-totals" class="eyebrow-line text-muted">{{ seasonId ? seasonOptions.find((s) => s.value === seasonId)?.label : 'Career' }} totals</h2>
            <div class="grid grid-cols-2 gap-3 sm:grid-cols-4">
              <UiStatTile label="K/D" :value="formatKd(totals.kills, totals.deaths)" :hint="`${totals.kills} kills · ${totals.deaths} deaths`" />
              <UiStatTile label="Maps" :value="totals.maps" :hint="`Map win ${percent(totals.map_wins, totals.maps)}`" />
              <UiStatTile label="Series" :value="`${totals.wins}–${totals.losses}`" :hint="`${totals.matches} matches`" />
              <UiStatTile label="MVPs" :value="totals.mvps" hint="Best K/D in the match (2+ maps)" />
              <UiStatTile label="Kills per map" :value="totals.maps ? (totals.kills / totals.maps).toFixed(1) : '—'" />
              <UiStatTile label="Deaths per map" :value="totals.maps ? (totals.deaths / totals.maps).toFixed(1) : '—'" />
              <UiStatTile label="Championships" :value="titles.length" :hint="titles.map((t) => t.season.name).join(', ') || undefined" />
              <UiStatTile label="Seasons" :value="seasons.filter((s) => s.maps).length" :hint="seasons.filter((s) => s.maps).map((s) => s.season.name).join(', ')" />
            </div>
          </section>

          <!-- Per season -->
          <section aria-labelledby="an-seasons" class="flex flex-col gap-3">
            <h2 id="an-seasons" class="eyebrow-line text-muted">Season by season</h2>
            <ul class="chamfer relative divide-y divide-line border border-line bg-surface">
              <li v-for="s in shownSeasons" :key="s.season.id" class="flex flex-col gap-2 px-4 py-3 text-sm">
                <div class="flex flex-wrap items-center gap-2">
                  <span class="font-semibold">{{ s.season.name }}</span>
                  <UiBadge v-if="s.season.champion" variant="accent">Champion</UiBadge>
                  <span class="text-xs text-muted">{{ s.teams.map((t) => t.tag).join(', ') || 'No team' }}</span>
                  <span class="ml-auto text-xs text-muted">
                    <template v-if="s.season.rank">Leaderboard #{{ s.season.rank }} of {{ s.season.ranked_of }}</template>
                    <template v-else-if="c.player.hidden_reason">Hidden from the leaderboard</template>
                    <template v-else-if="s.maps">Not ranked ({{ s.season.min_maps }}+ maps needed)</template>
                    <template v-else>Rostered, no maps</template>
                  </span>
                </div>
                <dl class="tnum grid grid-cols-3 gap-2 sm:grid-cols-6">
                  <div><dt class="eyebrow text-faint">Maps</dt><dd class="font-semibold">{{ s.maps }}</dd></div>
                  <div>
                    <dt class="eyebrow text-faint">K/D</dt>
                    <dd class="font-semibold">{{ s.maps ? s.kd.toFixed(2) : '—' }} <span v-if="s.kdChange != null" class="text-xs" :class="changeClass(s.kdChange)">{{ signed(s.kdChange) }}</span></dd>
                  </div>
                  <div>
                    <dt class="eyebrow text-faint">Map win</dt>
                    <dd class="font-semibold">{{ s.winPct != null ? `${s.winPct}%` : '—' }} <span v-if="s.winPctChange != null" class="text-xs" :class="changeClass(s.winPctChange)">{{ signed(s.winPctChange, 1) }}</span></dd>
                  </div>
                  <div><dt class="eyebrow text-faint">Kills</dt><dd class="font-semibold">{{ s.kills }}</dd></div>
                  <div><dt class="eyebrow text-faint">Series</dt><dd class="tnum font-semibold">{{ s.wins }}–{{ s.losses }}</dd></div>
                  <div><dt class="eyebrow text-faint">MVPs</dt><dd class="font-semibold">{{ s.mvps }}</dd></div>
                </dl>
              </li>
            </ul>
          </section>

          <!-- Trends -->
          <section aria-labelledby="an-trends" class="grid grid-cols-1 gap-4 lg:grid-cols-2">
            <h2 id="an-trends" class="sr-only">Trends</h2>
            <div v-if="!seasonId" class="chamfer relative flex flex-col gap-2 border border-line bg-surface p-4">
              <h3 class="eyebrow-line text-muted">K/D by season</h3>
              <AnalysisKdChart v-if="seasonPoints.length > 1" :points="seasonPoints" label="K/D by season" />
              <p v-else class="text-sm text-muted">One season so far: the season-to-season line starts once they've played a second.</p>
            </div>
            <div class="chamfer relative flex flex-col gap-2 border border-line bg-surface p-4" :class="seasonId ? 'lg:col-span-2' : ''">
              <h3 class="eyebrow-line text-muted">K/D by week</h3>
              <AnalysisKdChart v-if="weeks.length" :points="weeks" label="K/D by week" />
              <p v-else class="text-sm text-muted">No maps yet.</p>
            </div>
          </section>

          <!-- Records -->
          <section aria-labelledby="an-records" class="flex flex-col gap-3">
            <h2 id="an-records" class="eyebrow-line text-muted">Records</h2>
            <div class="grid grid-cols-1 gap-3 sm:grid-cols-3">
              <div class="chamfer relative border border-line bg-surface p-4">
                <p class="eyebrow text-faint">Most kills in a map</p>
                <template v-if="records.mostKillsMap">
                  <p class="tnum mt-1 text-2xl font-bold">{{ records.mostKillsMap.kills }}<span class="text-base text-muted">–{{ records.mostKillsMap.deaths }}</span></p>
                  <p class="text-xs text-muted">
                    {{ records.mostKillsMap.mode ?? 'Map' }} · {{ records.mostKillsMap.map ?? '' }} ·
                    <RouterLink :to="`/matches/${records.mostKillsMap.match_id}`" class="link">match</RouterLink>
                  </p>
                </template>
                <p v-else class="text-sm text-muted">—</p>
              </div>
              <div class="chamfer relative border border-line bg-surface p-4">
                <p class="eyebrow text-faint">Most kills in a match</p>
                <template v-if="records.mostKillsMatch">
                  <p class="tnum mt-1 text-2xl font-bold">{{ records.mostKillsMatch.kills }}<span class="text-base text-muted">–{{ records.mostKillsMatch.deaths }}</span></p>
                  <p class="text-xs text-muted">
                    {{ records.mostKillsMatch.maps }} maps vs {{ team(records.mostKillsMatch.opponent_id)?.tag ?? 'TBD' }} ·
                    <RouterLink :to="`/matches/${records.mostKillsMatch.match_id}`" class="link">match</RouterLink>
                  </p>
                </template>
                <p v-else class="text-sm text-muted">—</p>
              </div>
              <div class="chamfer relative border border-line bg-surface p-4">
                <p class="eyebrow text-faint">Best match K/D</p>
                <template v-if="records.bestMatchKd">
                  <p class="tnum mt-1 text-2xl font-bold">{{ formatKd(records.bestMatchKd.kills, records.bestMatchKd.deaths) }}</p>
                  <p class="text-xs text-muted">
                    <span class="tnum">{{ records.bestMatchKd.kills }}–{{ records.bestMatchKd.deaths }}</span> vs {{ team(records.bestMatchKd.opponent_id)?.tag ?? 'TBD' }} ·
                    <RouterLink :to="`/matches/${records.bestMatchKd.match_id}`" class="link">match</RouterLink>
                  </p>
                </template>
                <p v-else class="text-sm text-muted">—</p>
              </div>
            </div>
          </section>

          <!-- Modes and maps -->
          <section aria-labelledby="an-modes" class="grid grid-cols-1 gap-4 lg:grid-cols-2">
            <h2 id="an-modes" class="sr-only">Modes and maps</h2>
            <div v-for="group in [{ title: 'By mode', rows: modes }, { title: 'By map', rows: maps }]" :key="group.title" class="flex flex-col gap-2">
              <h3 class="eyebrow-line text-muted">{{ group.title }}</h3>
              <table class="chamfer relative w-full border border-line bg-surface text-sm">
                <thead>
                  <tr class="border-b border-line text-left">
                    <UiSortHeader v-model:sort="groupSort[group.title]" col="name" :label="group.title === 'By mode' ? 'Mode' : 'Map'" class="eyebrow px-3 py-2 text-faint" />
                    <UiSortHeader v-model:sort="groupSort[group.title]" col="maps" label="Maps" numeric class="eyebrow px-3 py-2 text-right text-faint" />
                    <UiSortHeader v-model:sort="groupSort[group.title]" col="kills" label="K–D" numeric title="Kills and deaths (sorts by kills)" class="eyebrow px-3 py-2 text-right text-faint" />
                    <UiSortHeader v-model:sort="groupSort[group.title]" col="kd" label="K/D" numeric class="eyebrow px-3 py-2 text-right text-faint" />
                    <UiSortHeader v-model:sort="groupSort[group.title]" col="win" label="Win" numeric class="eyebrow px-3 py-2 text-right text-faint" />
                  </tr>
                </thead>
                <tbody class="tnum divide-y divide-line">
                  <tr v-for="b in sortedBreakdown(group.title, group.rows)" :key="b.name">
                    <th scope="row" class="px-3 py-2 text-left font-medium">{{ b.name }}</th>
                    <td class="px-3 py-2 text-right">{{ b.maps }}</td>
                    <td class="px-3 py-2 text-right text-muted">{{ b.kills }}–{{ b.deaths }}</td>
                    <td class="px-3 py-2 text-right font-semibold">{{ kd(b.kills, b.deaths).toFixed(2) }}</td>
                    <td class="px-3 py-2 text-right">{{ percent(b.wins, b.maps) }}</td>
                  </tr>
                  <tr v-if="!group.rows.length"><td colspan="5" class="px-3 py-3 text-muted">No maps.</td></tr>
                </tbody>
              </table>
            </div>
          </section>

          <!-- Team and roster history -->
          <section aria-labelledby="an-teams" class="flex flex-col gap-3">
            <h2 id="an-teams" class="eyebrow-line text-muted">Team history</h2>
            <ul class="chamfer relative divide-y divide-line border border-line bg-surface">
              <li v-for="h in history" :key="`${h.season.id}:${h.team.id}`" class="flex flex-wrap items-center gap-3 px-4 py-3 text-sm">
                <TeamLogo :tag="h.team.tag" :logo-url="h.team.logo_url" size="sm" decorative />
                <span class="min-w-0 flex-1">
                  <RouterLink :to="`/teams/${h.team.id}`" class="block truncate font-medium link-hover">{{ h.team.name }} [{{ h.team.tag }}]</RouterLink>
                  <span class="block text-xs text-muted">
                    {{ h.season.name }}<template v-if="h.roster && roleText(h.roster)"> · {{ roleText(h.roster) }}</template><template v-else-if="!h.roster"> · played, not on the roster now</template>
                  </span>
                </span>
                <UiBadge v-if="h.season.champion_team_ids.includes(h.team.id)" variant="accent">Champion</UiBadge>
                <span class="tnum text-xs text-muted">{{ h.maps }} {{ h.maps === 1 ? 'map' : 'maps' }}</span>
              </li>
              <li v-if="!history.length" class="px-4 py-3 text-sm text-muted">No teams.</li>
            </ul>
          </section>

          <!-- Match history -->
          <section aria-labelledby="an-matches" class="flex flex-col gap-3">
            <h2 id="an-matches" class="eyebrow-line text-muted">Match history ({{ matches.length }})</h2>
            <ul class="chamfer relative divide-y divide-line border border-line bg-surface">
              <li v-for="m in matches" :key="m.match_id" class="flex flex-wrap items-center gap-x-3 gap-y-1 px-4 py-2.5 text-sm">
                <span
                  class="tnum w-6 shrink-0 text-center font-heading"
                  :class="m.won === true ? 'text-win' : m.won === false ? 'text-loss' : 'text-muted'"
                  :aria-label="m.won === true ? 'Win' : m.won === false ? 'Loss' : 'No result'"
                >{{ m.won === true ? 'W' : m.won === false ? 'L' : '–' }}</span>
                <span class="min-w-0 flex-1">
                  <RouterLink :to="`/matches/${m.match_id}`" class="block truncate font-medium link-hover">
                    {{ team(m.team_id)?.tag ?? '?' }} vs {{ team(m.opponent_id)?.tag ?? '?' }}
                    <span class="tnum text-muted">{{ m.team_series ?? 0 }}–{{ m.opponent_series ?? 0 }}</span>
                  </RouterLink>
                  <span class="block text-xs text-muted">
                    {{ m.stage === 'playoff' ? slotName(m.bracket_slot) ?? 'Playoffs' : weekLabel(m.week) }} ·
                    <LeagueTime :iso="m.scheduled_at" />
                  </span>
                </span>
                <UiBadge v-if="m.mvp" variant="accent">MVP</UiBadge>
                <span class="tnum text-right text-xs text-muted">
                  {{ m.kills }}–{{ m.deaths }} · <span class="font-semibold text-text">{{ formatKd(m.kills, m.deaths) }}</span> · {{ m.maps }} {{ m.maps === 1 ? 'map' : 'maps' }}
                </span>
              </li>
              <li v-if="!matches.length" class="px-4 py-3 text-sm text-muted">No matches.</li>
            </ul>
          </section>

          <p class="text-xs text-muted">
            From caster stat sheets and the imported Season 1 stats (confirmed, counted matches; no preseason). There's no damage stat: casters enter kills and deaths only.
            Every ratio is worked out from summed kills, deaths and maps. Stats follow the account across team and name changes.
          </p>
        </div>
      </UiLoadGate>
    </div>
  </div>
</template>
