<script setup lang="ts">
import { computed } from 'vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCountdown from '@/components/ui/UiCountdown.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import { useReady } from '@/composables/useReady'
import MatchCard from '@/components/match/MatchCard.vue'
import { site } from '@/config/site'
import { homeContent as c } from '@/content/home'
import { useSeasonSchedule } from '@/composables/useMatches'
import { useDivisionTables, useLeaderboards } from '@/composables/useStats'
import { formatWinPct } from '@/lib/leaderboard'
import { byPlay } from '@/lib/matchGroups'
import { useLiveBroadcasts } from '@/composables/useBroadcasts'
import { streamPlatform } from '@/lib/broadcast'
import { formatLeagueTime, toZoned } from '@/lib/time'
import { ArrowRight } from 'lucide-vue-next'
import DiscordGlyph from '@/components/brand/DiscordGlyph.vue'
import ResultsTicker from '@/components/layout/ResultsTicker.vue'
import HomeHero from '@/components/home/HomeHero.vue'
import TeamLineup from '@/components/home/TeamLineup.vue'
import SeasonTrack from '@/components/season/SeasonTrack.vue'
import { useActiveSeason } from '@/composables/useActiveSeason'
import { getSeasonPhase, nextMilestone, phaseLabel, seasonSteps, stepDates } from '@/lib/seasonPhase'
import { navIcons } from '@/components/layout/navIcons'
import { useSiteCounts } from '@/composables/useStats'
import { useRecentResults } from '@/composables/useRecentResults'
import { useAuthStore } from '@/stores/auth'
import type { NavIcon } from '@/config/site'

const auth = useAuthStore()
const { counts, loading: countsLoading } = useSiteCounts()
const { results: recentResults, loaded: resultsLoaded } = useRecentResults()
const plural = (n: number, one: string, many: string) => (n === 1 ? one : many)
const featureIcon = (icon: string) => (icon === 'discord' ? DiscordGlyph : navIcons[icon as NavIcon])

const { season, matches, loading } = useSeasonSchedule()
const seasonId = computed(() => season.value?.id)
const { tables, loading: standingsLoading } = useDivisionTables(seasonId)
// Season 2 on: each division has its own lineup, since they never play each other.
const topTables = computed(() => tables.value.filter((t) => t.rows.length))
const { boards, loading: boardsLoading } = useLeaderboards(seasonId, 1)
const { season: activeSeason, loading: seasonLoading } = useActiveSeason()
const { live, loaded: liveLoaded } = useLiveBroadcasts()

// Render the page only once everything on it has arrived, so sections never pop in or swap.
const ready = useReady(
  () =>
    loading.value ||
    seasonLoading.value ||
    standingsLoading.value ||
    boardsLoading.value ||
    !liveLoaded.value ||
    (!auth.isSignedIn && (countsLoading.value || !resultsLoaded.value)),
)

const now = Date.now()
const inSeason = computed(() => season.value?.status === 'regular' || season.value?.status === 'playoffs')

const signups = computed(() => season.value?.status === 'signups')
const played = computed(() => topTables.value.some((t) => t.rows.some((r) => r.played > 0)))

// Where the season is, for the hero and the road.
const hasPreseason = computed(() => matches.value.some((m) => m.stage === 'preseason'))
const phase = computed(() => (activeSeason.value ? getSeasonPhase(activeSeason.value, new Date(now), hasPreseason.value) : null))
const steps = computed(() => (activeSeason.value ? seasonSteps(activeSeason.value, hasPreseason.value) : []))
const stepNotes = computed(() => (activeSeason.value ? { signups: signups.value ? 'Open now' : 'Closed', ...stepDates(activeSeason.value), complete: 'To be decided' } : {}))
const milestone = computed(() => (activeSeason.value ? nextMilestone(activeSeason.value, new Date(now)) : null))
const status = computed(() => {
  if (!activeSeason.value || !phase.value) return c.status
  return `${activeSeason.value.name}, ${phase.value === 'signups' ? 'signups open' : phaseLabel(phase.value).toLowerCase()}`
})

// Tonight (league date) or the next match night.
const upcoming = computed(() =>
  matches.value
    // Matches without an agreed time yet (team-scheduled) only show once they have one.
    .filter((m) => !m.timeTbd && new Date(m.scheduledAt).getTime() > now - 3 * 3600_000 && !['confirmed', 'forfeit', 'cancelled'].includes(m.status))
    .sort((a, b) => a.scheduledAt.localeCompare(b.scheduledAt)),
)
const nextNight = computed(() => {
  const first = upcoming.value[0]
  if (!first) return null
  const date = toZoned(first.scheduledAt, season.value?.timezone).date
  return {
    date,
    isTonight: date === toZoned(new Date(now).toISOString(), season.value?.timezone).date,
    startsAt: first.scheduledAt,
    matches: upcoming.value.filter((m) => toZoned(m.scheduledAt, season.value?.timezone).date === date).sort(byPlay),
  }
})
const latest = computed(() =>
  matches.value
    .filter((m) => (m.status === 'confirmed' || m.status === 'forfeit') && m.counted)
    .sort((a, b) => b.scheduledAt.localeCompare(a.scheduledAt))
    .slice(0, 5),
)
const leaders = computed(() =>
  [
    { label: 'K/D', row: boards.value.kd[0], value: (boards.value.kd[0]?.kd ?? 0).toFixed(2) },
    { label: 'Kills', row: boards.value.kills[0], value: String(boards.value.kills[0]?.kills ?? 0) },
    { label: 'Map win %', row: boards.value.win_pct[0], value: formatWinPct(boards.value.win_pct[0]?.win_pct ?? 0) },
  ].filter((l) => l.row),
)
</script>

<template>
  <UiLoadGate :ready="ready" label="Loading the home page…">
    <div v-if="!auth.isSignedIn && recentResults.length" class="h-11 border-b border-line bg-rail print:hidden"><div class="mx-auto flex h-full max-w-7xl px-2"><ResultsTicker /></div></div>
    <HomeHero :status="status" :next="milestone">
      <template v-if="auth.isSignedIn" #actions>
        <UiButton :to="inSeason ? '/matches' : '/season'" variant="accent" size="lg">{{ inSeason ? 'See the schedule' : 'Season hub' }}</UiButton>
        <UiButton to="/dashboard" variant="secondary" size="lg">Your dashboard</UiButton>
      </template>
      <template v-else #actions>
        <UiButton to="/login" variant="accent" size="lg">Join the league</UiButton>
        <UiButton to="/watch" variant="secondary" size="lg">Watch matches</UiButton>
      </template>
    </HomeHero>

    <div class="mx-auto flex max-w-7xl flex-col gap-14 px-4 pt-4 pb-14 sm:gap-20 sm:px-6 sm:pb-20">
      <!-- Live now -->
      <section v-if="live.length" v-reveal aria-labelledby="live-title">
        <h2 id="live-title" class="mb-4 flex items-center gap-2 font-heading text-2xl">
          <span class="size-2.5 animate-pulse rounded-full bg-live motion-reduce:animate-none" aria-hidden="true" />
          Live now
        </h2>
        <ul class="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-3">
          <li v-for="b in live" :key="b.matchId" class="chamfer card-accent relative flex items-center gap-3 border border-accent-dim bg-surface p-4 [--chamfer-line:var(--color-accent-dim)]">
            <span class="min-w-0 flex-1">
              <RouterLink :to="`/matches/${b.matchId}`" class="block truncate font-heading text-lg link-hover">{{ b.homeTag }} vs {{ b.awayTag }}</RouterLink>
              <span class="block truncate text-xs text-muted">Cast by {{ b.caster }} on {{ streamPlatform(b.url) }}</span>
            </span>
            <UiButton :to="{ path: '/watch', query: { match: b.matchId } }" variant="accent" size="sm">Watch<span class="sr-only"> {{ b.homeName }} vs {{ b.awayName }}</span></UiButton>
          </li>
        </ul>
      </section>

      <!-- Next match night -->
      <section v-if="nextNight" v-reveal aria-labelledby="next-title">
        <template v-if="nextNight">
          <div class="mb-4 flex flex-wrap items-end justify-between gap-4">
            <div>
              <p class="eyebrow-line text-muted">{{ nextNight.isTonight ? "Today's matches" : 'Next matches' }}</p>
              <h2 id="next-title" class="mt-1 font-heading text-3xl">{{ formatLeagueTime(nextNight.startsAt, season?.timezone) }}</h2>
            </div>
            <UiCountdown :to="nextNight.startsAt" ended-label="Matches are on" />
          </div>
          <ul class="grid grid-cols-1 gap-3 sm:grid-cols-2" :class="nextNight.matches.length % 4 ? 'lg:grid-cols-3' : 'xl:grid-cols-4'">
            <li v-for="(m, i) in nextNight.matches" :key="m.id" v-reveal="i * 70" class="min-w-0"><MatchCard :match="m" /></li>
          </ul>
        </template>
      </section>

      <!-- Who's playing -->
      <section v-if="topTables.length" aria-labelledby="lineup-title">
        <div class="mb-5 flex items-end justify-between gap-4">
          <h2 id="lineup-title" class="font-heading text-3xl sm:text-5xl">{{ signups ? "Who's in so far" : 'The lineup' }}</h2>
          <RouterLink :to="played ? '/standings' : '/teams'" class="shrink-0 text-sm link">{{ played ? 'Standings' : 'All rosters' }}</RouterLink>
        </div>
        <div class="flex flex-col gap-8">
          <div v-for="t in topTables" :key="t.division?.id ?? 'league'">
            <h3 v-if="t.division" class="mb-2 font-heading text-xl text-muted">{{ t.division.name }}</h3>
            <TeamLineup :teams="t.rows" :label="t.division ? `${t.division.name} teams` : 'Teams'" :open="signups && !auth.team" />
          </div>
        </div>
      </section>

      <!-- The road ahead, until there are results to show -->
      <section v-if="activeSeason && !latest.length" aria-labelledby="road-title">
        <div class="mb-5 flex items-end justify-between gap-4">
          <h2 id="road-title" class="font-heading text-3xl sm:text-5xl">The road to a title</h2>
          <RouterLink to="/season" class="shrink-0 text-sm link">Season hub</RouterLink>
        </div>
        <SeasonTrack :steps="steps" :current-key="phase" :notes="stepNotes" />
      </section>

      <!-- Latest results + leaders -->
      <div v-if="latest.length" class="grid grid-cols-1 gap-10" :class="leaders.length ? 'lg:grid-cols-[1.6fr_1fr]' : ''">
        <section aria-labelledby="results-title">
          <div class="mb-4 flex items-end justify-between">
            <h2 id="results-title" class="font-heading text-3xl">Latest results</h2>
            <RouterLink to="/matches" class="text-sm link">All matches</RouterLink>
          </div>
          <ul class="grid grid-cols-1 gap-2">
            <li v-for="m in latest" :key="m.id" class="min-w-0"><MatchCard :match="m" layout="row" /></li>
          </ul>
        </section>
        <section v-if="leaders.length" aria-labelledby="leaders-title">
          <div class="mb-4 flex items-end justify-between">
            <h2 id="leaders-title" class="font-heading text-3xl">Season leaders</h2>
            <RouterLink to="/leaderboard" class="text-sm link">Leaderboard</RouterLink>
          </div>
          <dl class="chamfer relative divide-y divide-line border border-line bg-surface">
            <div v-for="l in leaders" :key="l.label" class="flex items-center justify-between gap-4 px-4 py-3.5">
              <div class="min-w-0">
                <dt class="text-sm text-muted">{{ l.label }}</dt>
                <dd class="truncate font-heading text-xl">
                  <RouterLink v-if="l.row?.user_id" :to="`/players/${l.row.user_id}`" class="link-hover">{{ l.row.name }}</RouterLink>
                  <span v-else>{{ l.row?.name }}</span>
                </dd>
              </div>
              <dd class="tnum text-3xl font-bold">{{ l.value }}</dd>
            </div>
          </dl>
        </section>
      </div>

      <!-- How the league works (visitors) -->
      <section v-if="!auth.isSignedIn" aria-labelledby="how-title">
        <div v-reveal>
          <h2 id="how-title" class="font-heading text-3xl sm:text-5xl">How the league works</h2>
          <p v-if="counts" class="mt-2 text-muted">{{ counts.players }} {{ plural(counts.players, 'player', 'players') }}, {{ counts.teams }} {{ plural(counts.teams, 'team', 'teams') }} and {{ counts.matches }} {{ plural(counts.matches, 'match', 'matches') }} played.</p>
        </div>
        <ul class="mt-8 grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3">
          <li v-for="(f, i) in c.features" :key="f.title" v-reveal="(i % 3) * 90">
            <component
              :is="'discord' in f ? 'a' : 'RouterLink'"
              v-bind="'discord' in f ? { href: site.discordInviteUrl, target: '_blank', rel: 'noopener noreferrer' } : { to: f.to }"
              class="chamfer ring-focus group relative flex h-full flex-col border border-line bg-surface p-6 transition-colors hover:border-line-strong hover:bg-surface-2 hover:[--chamfer-line:var(--color-line-strong)]"
            >
              <span class="grid size-11 place-items-center border border-line-strong bg-surface-2 text-text">
                <component :is="featureIcon(f.icon)" class="size-5" aria-hidden="true" />
              </span>
              <h3 class="mt-4 font-heading text-xl">{{ f.title }}</h3>
              <p class="mt-2 flex-1 text-sm leading-relaxed text-muted">{{ f.body }}</p>
              <span class="mt-4 inline-flex items-center gap-1 text-sm font-semibold text-text">
                {{ 'discord' in f ? 'Join the Discord' : 'Learn more' }}
                <ArrowRight class="size-4 transition-transform group-hover:translate-x-0.5 motion-reduce:transition-none" aria-hidden="true" />
              </span>
            </component>
          </li>
        </ul>
      </section>

      <!-- CTA band -->
      <section
        v-if="!auth.isSignedIn"
        v-reveal
        aria-labelledby="cta-title"
        class="texture-crack-ink chamfer relative flex flex-col gap-6 bg-brand p-8 text-on-brand [--chamfer-line:var(--color-brand)] [--cut:20px] sm:flex-row sm:items-center sm:justify-between sm:p-10"
      >
        <div>
          <h2 id="cta-title" class="font-heading text-3xl sm:text-4xl">{{ c.cta.title }}</h2>
          <p class="mt-2 max-w-lg text-on-brand/85">{{ c.cta.body }}</p>
        </div>
        <RouterLink
          to="/login"
          class="chamfer chamfer-sm ring-focus relative inline-flex h-12 shrink-0 items-center justify-center bg-bg px-6 font-heading tracking-wide text-text uppercase [--chamfer-line:var(--color-bg)] hover:bg-surface-2"
        >
          Join the league
        </RouterLink>
      </section>
      <section v-else v-reveal aria-labelledby="cta-title" class="chamfer texture-crack relative flex flex-col gap-6 border border-line bg-surface p-6 sm:flex-row sm:items-center sm:justify-between sm:p-8">
        <div>
          <h2 id="cta-title" class="font-heading text-2xl">Looking for players?</h2>
          <p class="mt-1 max-w-lg text-sm text-muted">Free agents post on the board and in Discord. Captains can invite them while they have an open spot.</p>
        </div>
        <div class="flex flex-wrap gap-3">
          <UiButton to="/free-agents">Free agents</UiButton>
          <UiButton :href="site.discordInviteUrl" variant="secondary">Join the Discord</UiButton>
        </div>
      </section>
    </div>
  </UiLoadGate>
</template>
