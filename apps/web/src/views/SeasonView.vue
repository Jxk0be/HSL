<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { Share2 } from 'lucide-vue-next'
import UiTabs from '@/components/ui/UiTabs.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import { useReady } from '@/composables/useReady'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import SeasonFormat from '@/components/season/SeasonFormat.vue'
import SeasonHero from '@/components/season/SeasonHero.vue'
import SeasonOverview from '@/components/season/SeasonOverview.vue'
import StandingsPanel from '@/components/season/StandingsPanel.vue'
import MatchesPanel from '@/components/season/MatchesPanel.vue'
import BracketPanel from '@/components/season/BracketPanel.vue'
import TeamGrid from '@/components/season/TeamGrid.vue'
import { useSeasonHub } from '@/composables/useSeasonHub'
import { useSeasonSchedule } from '@/composables/useMatches'
import { useTeamList } from '@/composables/useTeams'
import { useToast } from '@/composables/useToast'
import { useAuthStore } from '@/stores/auth'
import { seasonChampions, seasonTotals } from '@/lib/seasonHub'
import { useDivisions } from '@/composables/useStats'
import { getSeasonPhase, nextMilestone, phaseLabel, seasonSteps, stepDates } from '@/lib/seasonPhase'
import { site } from '@/config/site'

const route = useRoute()
const router = useRouter()
const auth = useAuthStore()
const toast = useToast()

const routeId = computed(() => (typeof route.params.id === 'string' ? route.params.id : null))
const hub = useSeasonHub(routeId)
const season = hub.season
const seasonId = computed(() => season.value?.id ?? null)

const { matches, loading: matchesLoading } = useSeasonSchedule(seasonId)
const { teams, loading: teamsLoading, error: teamsError } = useTeamList(seasonId)
// The hero (phase, call to action, stepper) needs the season and its matches.
const ready = useReady(() => hub.loading.value || matchesLoading.value)

type Tab = 'overview' | 'standings' | 'matches' | 'bracket' | 'teams' | 'rules'
const tab = ref<Tab>('overview')
const tabs = [
  { value: 'overview', label: 'Overview' },
  { value: 'standings', label: 'Standings' },
  { value: 'matches', label: 'Matches' },
  { value: 'bracket', label: 'Bracket' },
  { value: 'teams', label: 'Teams' },
  { value: 'rules', label: 'Format & rules' },
] as const

const hasPreseason = computed(() => matches.value.some((m) => m.stage === 'preseason'))
const steps = computed(() => (season.value ? seasonSteps(season.value, hasPreseason.value) : []))
const phase = computed(() => (season.value ? getSeasonPhase(season.value, new Date(), hasPreseason.value) : null))
const milestone = computed(() => (season.value ? nextMilestone(season.value) : null))
const isComplete = computed(() => season.value?.status === 'complete')

// ---- The viewer's next step ---------------------------------------------------------
const myMatch = computed(() => {
  const id = auth.team?.id
  if (!id) return null
  return (
    matches.value.find(
      (m) => (m.home.id === id || m.away.id === id) && !['confirmed', 'forfeit', 'cancelled'].includes(m.status),
    ) ?? null
  )
})
const cta = computed<{ label: string; to: string } | null>(() => {
  const s = season.value
  if (!s || isComplete.value) return null
  if (s.status === 'signups' && auth.isSignedIn && !auth.team && auth.canPlay) return { label: 'Create a team', to: '/my-team' }
  const m = myMatch.value
  if (m) {
    const start = new Date(m.scheduledAt).getTime()
    const now = Date.now()
    if (!m.timeTbd && now >= start - 15 * 60_000 && now <= start + 30 * 60_000) return { label: 'Check in', to: `/matches/${m.id}` }
    return { label: 'View my match', to: `/matches/${m.id}` }
  }
  return null
})

// ---- Header -----------------------------------------------------------------------
const { divisions, multi } = useDivisions(() => season.value?.id)
const winners = computed(() => {
  const order = (id: string | null) => divisions.value.findIndex((d) => d.id === id)
  return seasonChampions(matches.value)
    .sort((a, b) => order(a.divisionId) - order(b.divisionId))
    .map((w) => ({ team: w.team, division: multi.value ? (divisions.value[order(w.divisionId)]?.name ?? null) : null }))
})
const stepNotes = computed(() => {
  const s = season.value
  if (!s) return {}
  return { signups: s.status === 'signups' ? 'Open now' : 'Closed', ...stepDates(s), complete: winners.value.map((w) => w.team.name).join(', ') || 'To be decided' }
})
const stats = computed(() => {
  const t = seasonTotals(matches.value)
  const signups = season.value?.status === 'signups'
  const teams = { label: 'Teams', value: String(hub.approvedTeams.value), hint: signups ? `of ${hub.capacity.value} spots` : undefined }
  if (!t.settled) return [teams]
  return [
    teams,
    { label: 'Series', value: String(t.settled) },
    { label: 'Maps played', value: String(t.maps) },
    { label: 'Went the distance', value: String(t.distance), hint: `of ${t.played} series` },
  ]
})

// ---- Share ------------------------------------------------------------------------
async function share() {
  const url = window.location.origin + (season.value ? `/season/${season.value.id}` : '/season')
  const title = `${season.value?.name ?? 'Season'} · ${site.name}`
  try {
    if (navigator.share) {
      await navigator.share({ title, url })
      return
    }
    await navigator.clipboard.writeText(url)
    toast.success('Link copied.')
  } catch (e) {
    if ((e as DOMException)?.name !== 'AbortError') toast.error('Could not share. Copy the address bar instead.')
  }
}

// ---- Season switcher ---------------------------------------------------------------
const switcher = computed({
  get: () => season.value?.id ?? '',
  set: (id: string) => void router.push({ path: `/season/${id}`, hash: route.hash }),
})
const seasonOptions = computed(() => hub.seasons.value.map((s) => ({ value: s.id, label: s.name })))

// The router sets the title after every navigation (including tab hash changes); name the season.
watch(
  [season, () => route.fullPath],
  ([s]) => {
    if (s) setTimeout(() => (document.title = `${s.name} · ${site.shortName}`))
  },
  { immediate: true },
)
</script>

<template>
  <div>
    <UiLoader v-if="!ready" label="Loading the season…" />
    <div v-else-if="!season" class="mx-auto max-w-7xl px-4 py-16 sm:px-6">
      <UiEmptyState
        :title="hub.notFound.value ? 'Season not found' : 'No season yet'"
        description="The season page goes up once an Admin publishes a season."
      >
        <UiButton :href="site.discordInviteUrl">Join the Discord</UiButton>
      </UiEmptyState>
    </div>

    <template v-else>
      <SeasonHero
        :name="season.name"
        :banner-url="season.banner_url"
        :phase="phaseLabel(phase ?? '')"
        :phase-key="phase"
        :steps="steps"
        :step-notes="stepNotes"
        :next="milestone"
        :champions="winners"
        :stats="stats"
      >
        <template #actions>
          <UiButton v-if="cta" :to="cta.to" variant="accent">{{ cta.label }}</UiButton>
          <UiButton variant="secondary" @click="share"><Share2 class="size-4" aria-hidden="true" />Share</UiButton>
          <div v-if="seasonOptions.length > 1" class="w-44"><UiSelect v-model="switcher" label="Season" hide-label :options="seasonOptions" /></div>
        </template>
      </SeasonHero>

      <div class="mx-auto max-w-7xl px-4 py-4 sm:px-6">
        <UiTabs v-model="tab" label="Season sections" :tabs="tabs" hash-sync>
          <template #default="{ active }">
            <div class="pt-2">
              <SeasonOverview
                v-if="active === 'overview' && matches.length"
                :season-id="season.id"
                :matches="matches"
                :playoff-teams="season.playoff_teams"
              />
              <!-- Before there's a schedule, the overview is how the season works. -->
              <SeasonFormat v-else-if="active === 'overview' || active === 'rules'" :season="season" />
              <StandingsPanel
                v-else-if="active === 'standings'"
                :season-id="season.id"
                :season-name="season.name"
                :playoff-teams="season.playoff_teams"
              />
              <MatchesPanel v-else-if="active === 'matches'" :matches="matches" :loading="matchesLoading" />
              <BracketPanel v-else-if="active === 'bracket'" :season-id="season.id" :season-name="season.name" />
              <TeamGrid v-else-if="active === 'teams'" :teams="teams" :loading="teamsLoading" :error="teamsError" :season-id="season.id" />
            </div>
          </template>
        </UiTabs>
      </div>
    </template>
  </div>
</template>
