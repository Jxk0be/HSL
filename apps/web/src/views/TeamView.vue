<script setup lang="ts">
import { weekLabel } from '@/lib/preseason'
import { computed, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCard from '@/components/ui/UiCard.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import { useReady } from '@/composables/useReady'
import TeamBanner from '@/components/team/TeamBanner.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import ScoreChip from '@/components/ui/ScoreChip.vue'
import RosterList from '@/components/team/RosterList.vue'
import TeamDiscordAlert from '@/components/team/TeamDiscordAlert.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import { useTeam } from '@/composables/useTeams'
import { useTeamDiscordPresence } from '@/composables/useDiscordPresence'
import { useSeasonSchedule } from '@/composables/useMatches'
import { useStandings, useTeamModeRecords, useTeamPlayerStats, useTeamRecord } from '@/composables/useStats'
import TeamStatsPanel from '@/components/team/TeamStatsPanel.vue'
import { useRecruitBoard } from '@/composables/useRecruiting'
import { useTeamImportedPlayers } from '@/composables/useImportedPlayers'
import UiTabs from '@/components/ui/UiTabs.vue'
import UiStatTile from '@/components/ui/UiStatTile.vue'
import { useAuthStore } from '@/stores/auth'
import { site } from '@/config/site'
import { forfeitScore } from '@/lib/reporting'

const route = useRoute()
const auth = useAuthStore()
const id = computed(() => (typeof route.params.id === 'string' ? route.params.id : null))
const { team, loading } = useTeam(id)
const isMine = computed(() => team.value && auth.team?.id === team.value.id)
const { matches, loading: matchesLoading } = useSeasonSchedule()
const { record, loading: recordLoading } = useTeamRecord(id)
const { records: modeRecords, loading: modesLoading } = useTeamModeRecords(id)
const { players: playerStats, loading: playerStatsLoading } = useTeamPlayerStats(id)

const teamMatches = computed(() => matches.value.filter((m) => m.home.id === id.value || m.away.id === id.value))
const done = (s: string) => s === 'confirmed' || s === 'forfeit'
const results = computed(() => teamMatches.value.filter((m) => done(m.status)).reverse())
const upcoming = computed(() => teamMatches.value.filter((m) => !done(m.status) && m.status !== 'cancelled').slice(0, 5))
const side = (m: (typeof teamMatches.value)[number]) => (m.home.id === id.value ? 'home' : 'away')
const opp = (m: (typeof teamMatches.value)[number]) => (side(m) === 'home' ? m.away : m.home)
const ours = (m: (typeof teamMatches.value)[number]) => {
  if (m.status === 'forfeit') return forfeitScore(m, id.value ?? '')
  return (side(m) === 'home' ? m.homeSeries : m.awaySeries) ?? 0
}
const theirs = (m: (typeof teamMatches.value)[number]) => {
  if (m.status === 'forfeit') return forfeitScore(m, opp(m).id)
  return (side(m) === 'home' ? m.awaySeries : m.homeSeries) ?? 0
}

const { rows: standings, loading: standingsLoading } = useStandings(() => team.value?.seasonId, null)
const standing = computed(() => standings.value.find((r) => r.team_id === id.value) ?? null)
const mapDiff = computed(() => {
  const d = record.value.mapsWon - record.value.mapsLost
  return d > 0 ? `+${d}` : String(d)
})
const { posts, loading: postsLoading } = useRecruitBoard()
const { status: discordStatus, loading: discordLoading } = useTeamDiscordPresence(id)
const { players: waiting, loading: waitingLoading } = useTeamImportedPlayers(id)
const ready = useReady(
  () =>
    loading.value ||
    matchesLoading.value ||
    recordLoading.value ||
    playerStatsLoading.value ||
    modesLoading.value ||
    standingsLoading.value ||
    postsLoading.value ||
    discordLoading.value ||
    waitingLoading.value,
)
const recruitPost = computed(() => posts.value.find((p) => p.teamId === id.value) ?? null)

type Tab = 'roster' | 'matches' | 'stats' | 'recruiting'
const tab = ref<Tab>('roster')
const tabs = computed(() => [
  { value: 'roster' as const, label: 'Roster' },
  { value: 'matches' as const, label: 'Matches' },
  { value: 'stats' as const, label: 'Stats' },
  { value: 'recruiting' as const, label: 'Recruiting' },
])

watch(team, (t) => {
  if (t) document.title = `${t.name} · ${site.shortName}`
})
</script>

<template>
  <div>
    <UiLoader v-if="!ready" label="Loading team…" />

    <div v-else-if="!team" class="mx-auto max-w-3xl px-4 py-16 sm:px-6">
      <UiEmptyState title="Team not found" description="This team doesn't exist or was removed.">
        <UiButton to="/teams" variant="secondary">All teams</UiButton>
      </UiEmptyState>
    </div>

    <template v-else>
      <section class="relative overflow-hidden border-b border-line" aria-labelledby="team-name">
        <div class="team-hero absolute inset-0" aria-hidden="true">
          <div class="absolute inset-0 bg-gradient-to-t from-bg via-bg/75 to-bg/20" />
        </div>
        <!-- The banner is a strip of its own, whole: nothing sits on top of it. -->
        <TeamBanner v-if="team.bannerUrl" :src="team.bannerUrl" class="aspect-[3/1] max-h-72 w-full border-b border-line" />
        <div
          class="relative mx-auto flex max-w-7xl flex-col gap-4 px-4 sm:flex-row sm:items-end sm:gap-6 sm:px-6"
          :class="team.bannerUrl ? 'py-5' : 'pt-12 pb-8 sm:pt-28'"
        >
          <div class="flex min-w-0 flex-1 items-start gap-3 sm:items-end sm:gap-6">
            <span class="shrink-0 sm:hidden"><TeamLogo :tag="team.tag" :name="team.name" :logo-url="team.logoUrl" size="lg" decorative /></span>
            <span class="hidden shrink-0 sm:block"><TeamLogo :tag="team.tag" :name="team.name" :logo-url="team.logoUrl" size="xl" decorative /></span>
            <div class="min-w-0 flex-1">
              <p class="eyebrow-line text-faint">{{ team.seasonName }}</p>
              <h1 id="team-name" class="title-xl mt-3 break-words">{{ team.name }}</h1>
              <p class="mt-3 flex flex-wrap gap-2">
                <UiBadge variant="outline">{{ team.tag }}</UiBadge>
                <UiBadge v-if="team.status === 'pending'" variant="accent">Awaiting approval</UiBadge>
                <UiBadge v-if="team.status === 'removed'" variant="loss">Removed</UiBadge>
                <UiBadge v-if="recruitPost" variant="accent">Recruiting</UiBadge>
              </p>
            </div>
          </div>
          <div class="flex flex-wrap gap-2">
            <UiButton v-if="isMine" to="/my-team" variant="secondary">Manage team</UiButton>
            <UiButton :href="site.discordInviteUrl">Join the Discord</UiButton>
          </div>
        </div>
      </section>

      <div class="mx-auto max-w-7xl px-4 py-6 sm:px-6">
        <!-- Rule 3.13, public: who on this roster isn't in the league Discord. -->
        <TeamDiscordAlert class="mb-6" :status="discordStatus" :roster="team.roster" :can-manage="Boolean(isMine && (auth.team?.isCaptain || auth.team?.isCoCaptain))" />
        <div class="grid grid-cols-2 gap-3 md:grid-cols-4">
          <UiStatTile label="Series" :value="`${record.wins}–${record.losses}`" hint="Regular season W–L" />
          <UiStatTile label="Map diff" :value="mapDiff" :hint="`${record.mapsWon}–${record.mapsLost} maps`" accent="neutral" />
          <UiStatTile label="Standing" :value="standing ? `#${standing.rank}` : '–'" accent="neutral" />
          <UiStatTile label="Forfeits" :value="team.forfeitCount" accent="neutral" />
        </div>
        <p v-if="team.description" class="mt-6 max-w-3xl whitespace-pre-line break-words text-muted">{{ team.description }}</p>

        <div class="mt-8">
          <UiTabs v-model="tab" :tabs="tabs" label="Team sections" hash-sync>
            <template #default="{ active }">
              <section v-if="active === 'roster'" aria-label="Roster">
                <p class="eyebrow mb-3 text-faint">{{ team.roster.length + waiting.length }} of {{ team.rules.max_roster }} players</p>
                <RosterList v-if="team.roster.length || !waiting.length" :players="team.roster" :caption="`${team.name} roster`" link-players />
                <div v-if="waiting.length" :class="team.roster.length ? 'mt-6' : ''">
                  <h3 class="eyebrow-line text-muted">Waiting to sign in</h3>
                  <p class="mt-1 text-sm text-muted">On the roster from the old league site. They show up above once they sign in with Discord.</p>
                  <ul class="mt-3 grid grid-cols-1 gap-2 sm:grid-cols-2 lg:grid-cols-3">
                    <li
                      v-for="p in waiting"
                      :key="p.id"
                      class="chamfer chamfer-sm relative flex items-center gap-2 border border-line bg-surface px-3 py-2.5 text-sm [--chamfer-line:var(--color-line)]"
                    >
                      <span class="min-w-0 flex-1 truncate font-semibold">{{ p.name }}</span>
                      <UiBadge v-if="p.isCaptain" variant="accent">Captain</UiBadge>
                      <span class="text-xs text-faint">{{ p.role === 'starter' ? 'Starter' : 'Sub' }}</span>
                    </li>
                  </ul>
                </div>
              </section>

              <div v-else-if="active === 'matches'" class="grid grid-cols-1 gap-6 lg:grid-cols-2">
                <UiCard accent="neutral" eyebrow="Schedule" title="Upcoming">
                  <p v-if="!upcoming.length" class="text-sm text-muted">No upcoming matches.</p>
                  <ul v-else class="flex flex-col gap-3 text-sm">
                    <li v-for="m in upcoming" :key="m.id" class="flex items-center gap-3">
                      <TeamLogo :tag="opp(m).tag" :name="opp(m).name" :logo-url="opp(m).logoUrl" size="sm" decorative />
                      <span class="min-w-0 flex-1">
                        <RouterLink :to="`/matches/${m.id}`" class="block truncate link-hover">{{ side(m) === 'home' ? 'vs' : '@' }} {{ opp(m).name }}</RouterLink>
                        <span class="text-xs text-muted">{{ weekLabel(m.week) }} · <template v-if="m.timeTbd">time TBD, by <LeagueTime :iso="m.scheduledAt" /></template><LeagueTime v-else :iso="m.scheduledAt" /></span>
                      </span>
                    </li>
                  </ul>
                </UiCard>
                <UiCard accent="neutral" eyebrow="Results" title="Past matches">
                  <p v-if="!results.length" class="text-sm text-muted">No matches played yet.</p>
                  <ul v-else class="flex flex-col gap-3 text-sm">
                    <li v-for="m in results" :key="m.id" class="flex items-center gap-3">
                      <ScoreChip :score="ours(m)" :opponent="theirs(m)" :result="m.status === 'forfeit' && (m.doubleForfeit || m.forfeitTeamId === id) ? 'FF' : undefined" />
                      <RouterLink :to="`/matches/${m.id}`" class="min-w-0 flex-1 truncate link-hover">{{ side(m) === 'home' ? 'vs' : '@' }} {{ opp(m).name }}</RouterLink>
                      <span v-if="!m.counted" class="text-xs text-faint" title="Kept as history. It doesn't count in standings or stats.">Not counted</span>
                      <span class="text-xs text-muted">{{ weekLabel(m.week, true) }}</span>
                    </li>
                  </ul>
                </UiCard>
              </div>

              <section v-else-if="active === 'stats'" aria-label="Stats">
                <TeamStatsPanel :mode-records="modeRecords" :players="playerStats" />
              </section>

              <section v-else-if="active === 'recruiting'" aria-label="Recruiting">
                <UiEmptyState v-if="!recruitPost" title="Not recruiting" description="This team doesn't have an open recruiting post right now." />
                <UiCard v-else accent="red" striped :title="`Looking for ${recruitPost.lookingFor === 'any' ? 'a player' : `a ${recruitPost.lookingFor}`}`">
                  <p class="text-sm text-muted">
                    Roles: {{ recruitPost.roles.length ? recruitPost.roles.join(', ') : 'Any' }}
                    <template v-if="recruitPost.availability"> · {{ recruitPost.availability }}</template>
                  </p>
                  <p v-if="recruitPost.note" class="mt-3 whitespace-pre-line text-text">{{ recruitPost.note }}</p>
                  <div class="mt-4"><UiButton to="/teams-recruiting">See all recruiting posts</UiButton></div>
                </UiCard>
              </section>
            </template>
          </UiTabs>
        </div>
      </div>
    </template>
  </div>
</template>

<style scoped>
.team-hero {
  background-image:
    var(--crack-bone),
    radial-gradient(rgb(236 231 222 / 0.06) 1px, transparent 1px),
    radial-gradient(circle at 85% 0%, rgb(236 231 222 / 0.08), transparent 60%),
    linear-gradient(135deg, var(--color-surface-3), var(--color-bg));
  background-size:
    180px 180px,
    14px 14px,
    100% 100%,
    100% 100%;
}
</style>
