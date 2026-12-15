<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import UiSelect from '@/components/ui/UiSelect.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import { useReady } from '@/composables/useReady'
import UiButton from '@/components/ui/UiButton.vue'
import MatchCard from '@/components/match/MatchCard.vue'
import { currentWeek, type MatchCardData } from '@/composables/useMatches'
import { groupMatches, type MatchGroup, type MatchView } from '@/lib/matchGroups'
import { playoffSeeds } from '@/lib/seasonHub'
import { site } from '@/config/site'
import { useDivisions } from '@/composables/useStats'

const props = withDefaults(defineProps<{ matches: MatchCardData[]; loading: boolean; syncQuery?: boolean }>(), {
  syncQuery: false,
})

const route = useRoute()
const router = useRouter()

/** 'all', 'pre' (preseason), 'w<N>' (regular week N) or 'po' (playoffs). */
const week = ref<string>('')
const team = ref<string>(props.syncQuery && typeof route.query.team === 'string' ? route.query.team : '')

// Default to the current week once matches load (unless a team filter shows the whole season).
watch(
  () => props.matches,
  (m) => {
    if (week.value || !m.length) return
    if (team.value) week.value = 'all'
    else if (!m.some((x) => x.stage === 'regular')) week.value = m.some((x) => x.stage === 'playoff') ? 'po' : 'pre'
    else if (m.some((x) => x.stage === 'playoff' && !['confirmed', 'forfeit', 'cancelled'].includes(x.status))) week.value = 'po'
    else week.value = `w${currentWeek(m)}`
  },
  { immediate: true },
)
watch(team, (t) => {
  if (props.syncQuery) void router.replace({ query: t ? { team: t } : {}, hash: route.hash })
  if (t) week.value = 'all'
})

const weekTabs = computed(() => {
  const weeks = [...new Set(props.matches.filter((m) => m.stage === 'regular').map((m) => m.week))].sort((a, b) => a - b)
  return [
    { value: 'all', label: 'All' },
    ...(props.matches.some((m) => m.stage === 'preseason') ? [{ value: 'pre', label: 'Preseason' }] : []),
    ...weeks.map((w) => ({ value: `w${w}`, label: `W${w}` })),
    ...(props.matches.some((m) => m.stage === 'playoff') ? [{ value: 'po', label: 'Playoffs' }] : []),
  ]
})
const teamOptions = computed(() => {
  const teams = new Map<string, string>()
  for (const m of props.matches) {
    teams.set(m.home.id, m.home.name)
    teams.set(m.away.id, m.away.name)
  }
  return [{ value: '', label: 'All teams' }, ...[...teams].sort((a, b) => a[1].localeCompare(b[1])).map(([value, label]) => ({ value, label }))]
})

// Season 2 on: a division filter (hidden with one division).
const { divisions, multi, loading: divisionsLoading } = useDivisions(() => props.matches[0]?.seasonId)
const division = ref('')
const divisionOptions = computed(() => [{ value: '', label: 'All divisions' }, ...divisions.value.map((d) => ({ value: d.id, label: d.name }))])

const groups = computed(() =>
  groupMatches(
    props.matches.filter(
      (m) =>
        (!team.value || m.home.id === team.value || m.away.id === team.value) &&
        (!multi.value || !division.value || m.divisionId === division.value),
    ),
    (week.value || 'all') as MatchView,
  ),
)
/** Long lists (the whole season) are strips; a week or the playoffs are posters, from sm up. */
const strips = computed(() => week.value === 'all')
/** A playoff round fills the row, so the matches get bigger as the bracket narrows. */
const posterCols = (g: MatchGroup<MatchCardData>) =>
  g.round === 3 ? '' : g.round === 2 ? 'sm:grid-cols-2' : 'sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4'
const seeds = computed(() => playoffSeeds(props.matches))
const live = computed(() => props.matches.filter((m) => m.broadcastLive))
const ready = useReady(() => props.loading || (props.matches.length > 0 && divisionsLoading.value))
</script>

<template>
  <UiLoadGate :ready="ready" class="flex flex-col gap-6" label="Loading matches…">
    <section v-if="live.length" aria-labelledby="live-title">
      <h2 id="live-title" class="eyebrow mb-3 text-live">Live now</h2>
      <ul class="grid grid-cols-1 gap-3 sm:grid-cols-2">
        <li v-for="m in live" :key="m.id" class="min-w-0" :class="live.length % 2 ? 'first:sm:col-span-2' : ''"><MatchCard :match="m" :seeds="seeds" /></li>
      </ul>
    </section>

    <UiEmptyState
      v-if="matches.length === 0"
      title="Schedule drops soon"
      description="The schedule is published once team signups close. Join the Discord to hear first."
    >
      <UiButton :href="site.discordInviteUrl">Join the Discord</UiButton>
    </UiEmptyState>
    <!-- The team filter sits on the same line as the week pills when there's room. -->
    <div v-else class="relative flex flex-col gap-4">
      <div class="flex flex-col gap-2 sm:flex-row lg:absolute lg:top-0 lg:right-0 lg:z-[1]">
        <div v-if="multi" class="sm:w-48"><UiSelect v-model="division" label="Division" hide-label :options="divisionOptions" /></div>
        <div class="sm:w-64"><UiSelect v-model="team" label="Team" hide-label :options="teamOptions" /></div>
      </div>
      <UiTabs v-model="week" :tabs="weekTabs" label="Week" variant="pill">
        <UiEmptyState v-if="!groups.length" title="No matches" description="Nothing matches these filters." />
        <div v-else class="flex flex-col gap-8 pt-2" aria-live="polite">
          <section v-for="g in groups" :key="g.key" :aria-label="g.key">
            <h3 v-if="g.title" class="mb-3 flex items-center gap-3 font-heading text-2xl before:h-px before:w-6 before:bg-accent sm:text-3xl">{{ g.title }}</h3>
            <!-- Phones always get strips: a week of matches fits in a couple of screens. -->
            <ul class="grid grid-cols-1 gap-2" :class="strips ? 'lg:grid-cols-2' : 'sm:hidden'">
              <li v-for="m in g.matches" :key="m.id" class="min-w-0"><MatchCard :match="m" layout="row" :for-team="team || null" /></li>
            </ul>
            <ul v-if="!strips" class="hidden gap-3 sm:grid" :class="posterCols(g)">
              <li v-for="m in g.matches" :key="m.id" class="min-w-0"><MatchCard :match="m" :for-team="team || null" :seeds="g.round ? seeds : undefined" /></li>
            </ul>
          </section>
        </div>
      </UiTabs>
    </div>
  </UiLoadGate>
</template>
