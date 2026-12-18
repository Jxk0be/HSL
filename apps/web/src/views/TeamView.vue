<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import MapRowArt from '@/components/maps/MapRowArt.vue'
import MatchCard from '@/components/match/MatchCard.vue'
import BanNotice from '@/components/team/BanNotice.vue'
import TeamDiscordAlert from '@/components/team/TeamDiscordAlert.vue'
import TeamHero from '@/components/team/TeamHero.vue'
import TeamResults from '@/components/team/TeamResults.vue'
import TeamRosterCards from '@/components/team/TeamRosterCards.vue'
import TeamStatsPanel from '@/components/team/TeamStatsPanel.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCard from '@/components/ui/UiCard.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import { useTeamDiscordPresence } from '@/composables/useDiscordPresence'
import { useTeamImportedPlayers } from '@/composables/useImportedPlayers'
import { useSeasonSchedule } from '@/composables/useMatches'
import { useReady } from '@/composables/useReady'
import { useRecruitBoard } from '@/composables/useRecruiting'
import { useTeamMapRecords } from '@/composables/useScoutReport'
import { useStandings, useTeamPlayerStats, useTeamRecord, useDivisions } from '@/composables/useStats'
import { useTeam } from '@/composables/useTeams'
import { useTeamBans } from '@/composables/useTeamBans'
import { site } from '@/config/site'
import { formatKd } from '@/lib/leaderboard'
import { formatRecord, topMaps } from '@/lib/scoutReport'
import { useAuthStore } from '@/stores/auth'

const RECENT = 4
const bans = useTeamBans()

const route = useRoute()
const auth = useAuthStore()
const id = computed(() => (typeof route.params.id === 'string' ? route.params.id : null))
const { team, loading } = useTeam(id)
const teamBan = computed(() => bans.teamBan(team.value?.id))
const isMine = computed(() => team.value && auth.team?.id === team.value.id)
// The team's own season, so a past season's team still shows its matches.
const { matches, loading: matchesLoading } = useSeasonSchedule(() => team.value?.seasonId)
const { record, loading: recordLoading } = useTeamRecord(id)
const { modes, loading: modesLoading } = useTeamMapRecords(id)
const { players: playerStats, loading: playerStatsLoading } = useTeamPlayerStats(id)
// Playoff stats are kept apart; they never count toward the regular-season numbers above.
const { players: playoffPlayerStats, loading: playoffStatsLoading } = useTeamPlayerStats(id, 'playoff')
// Season 2 on: the team's place within its own division (with one division, the whole league as before).
const { multi: multiDivision, loading: divisionsLoading } = useDivisions(() => team.value?.seasonId)
const { rows: standings, loading: standingsLoading } = useStandings(
  () => team.value?.seasonId,
  () => (multiDivision.value ? team.value?.divisionId : null),
)
const { posts, loading: postsLoading } = useRecruitBoard()
const { status: discordStatus, loading: discordLoading } = useTeamDiscordPresence(id)
const { players: waiting, loading: waitingLoading } = useTeamImportedPlayers(id)
const ready = useReady(
  () =>
    loading.value ||
    matchesLoading.value ||
    recordLoading.value ||
    playerStatsLoading.value ||
    playoffStatsLoading.value ||
    modesLoading.value ||
    standingsLoading.value ||
    divisionsLoading.value ||
    postsLoading.value ||
    discordLoading.value ||
    waitingLoading.value,
)

const teamMatches = computed(() => matches.value.filter((m) => m.home.id === id.value || m.away.id === id.value))
const done = (s: string) => s === 'confirmed' || s === 'forfeit'
const results = computed(() => teamMatches.value.filter((m) => done(m.status)).reverse())
const upcoming = computed(() => teamMatches.value.filter((m) => !done(m.status) && m.status !== 'cancelled'))
const next = computed(() => upcoming.value[0] ?? null)
const top = computed(() => topMaps(modes.value))
const recruitPost = computed(() => posts.value.find((p) => p.teamId === id.value) ?? null)
const standing = computed(() => standings.value.find((r) => r.team_id === id.value) ?? null)

const stats = computed(() => {
  const r = record.value
  const out: { label: string; value: string; hint?: string }[] = []
  if (r.wins + r.losses) {
    const diff = r.mapsWon - r.mapsLost
    if (standing.value) out.push({ label: 'Standing', value: `#${standing.value.rank}`, hint: `of ${standings.value.length}` })
    out.push({ label: 'Series', value: `${r.wins}–${r.losses}` })
    out.push({ label: 'Maps', value: `${r.mapsWon}–${r.mapsLost}`, hint: diff > 0 ? `+${diff}` : String(diff) })
  }
  const kills = playerStats.value.reduce((s, p) => s + p.kills, 0)
  const deaths = playerStats.value.reduce((s, p) => s + p.deaths, 0)
  if (kills) out.push({ label: 'Team K/D', value: formatKd(kills / Math.max(deaths, 1)) })
  if (team.value) {
    out.push({ label: 'Players', value: String(team.value.roster.length + waiting.value.length), hint: `of ${team.value.rules.max_roster}` })
    if (team.value.forfeitCount) out.push({ label: 'Forfeits', value: String(team.value.forfeitCount) })
  }
  return out
})

type Tab = 'overview' | 'matches' | 'stats'
const tab = ref<Tab>('overview')
const tabs = [
  { value: 'overview' as const, label: 'Overview' },
  { value: 'matches' as const, label: 'Matches' },
  { value: 'stats' as const, label: 'Maps & stats' },
]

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
      <TeamHero :team="team" :division="multiDivision ? team.division : null" :recruiting="!!recruitPost" :stats="stats" :last5="standing?.last5 ?? []">
        <template #actions>
          <UiButton v-if="isMine" to="/my-team" variant="secondary" size="sm">Manage team</UiButton>
          <UiButton v-if="standing && standing.played > 0" :to="`/recap/${team.seasonId}/team/${team.id}`" variant="secondary" size="sm">Season recap</UiButton>
        </template>
      </TeamHero>

      <div class="mx-auto max-w-7xl px-4 py-6 sm:px-6">
        <!-- Rule 3.13, public: who on this roster isn't in the league Discord. -->
        <BanNotice v-if="teamBan" class="mb-6" :ban="teamBan" kind="team" />
        <TeamDiscordAlert v-else class="mb-6" :status="discordStatus" :roster="team.roster" :can-manage="Boolean(isMine && (auth.team?.isCaptain || auth.team?.isCoCaptain))" />

        <UiTabs v-model="tab" :tabs="tabs" label="Team sections" hash-sync>
          <template #default="{ active }">
            <div v-if="active === 'overview'" class="flex flex-col gap-8">
              <UiCard v-if="recruitPost" accent="neutral" :title="`Looking for ${recruitPost.lookingFor === 'any' ? 'a player' : `a ${recruitPost.lookingFor}`}`">
                <p class="text-sm text-muted">
                  Roles: {{ recruitPost.roles.length ? recruitPost.roles.join(', ') : 'Any' }}
                  <template v-if="recruitPost.availability"> · {{ recruitPost.availability }}</template>
                </p>
                <p v-if="recruitPost.note" class="mt-2 whitespace-pre-line break-words">{{ recruitPost.note }}</p>
                <div class="mt-4"><UiButton to="/teams-recruiting" size="sm">See the post</UiButton></div>
              </UiCard>

              <section aria-labelledby="team-roster">
                <h2 id="team-roster" class="eyebrow-line mb-3 text-muted">Roster</h2>
                <TeamRosterCards :players="team.roster" :waiting="waiting" :stats="playerStats" :max-starters="team.rules.max_starters" />
              </section>

              <div v-if="teamMatches.length" class="grid grid-cols-1 gap-x-3 gap-y-8 md:grid-cols-2 lg:grid-cols-3">
                <section v-if="next" aria-labelledby="team-next" class="flex flex-col">
                  <h2 id="team-next" class="eyebrow-line mb-3 text-muted">Next match</h2>
                  <MatchCard :match="next" />
                </section>
                <section v-if="results.length" aria-labelledby="team-recent" class="flex flex-col" :class="next && top.length ? '' : 'lg:col-span-2'">
                  <h2 id="team-recent" class="eyebrow-line mb-3 text-muted">Latest results</h2>
                  <div class="chamfer relative flex-1 border border-line bg-surface">
                    <TeamResults :matches="results.slice(0, RECENT)" :team-id="team.id" />
                  </div>
                </section>
                <section v-if="top.length" aria-labelledby="team-maps" class="flex flex-col">
                  <h2 id="team-maps" class="eyebrow-line mb-3 text-muted">Most map wins</h2>
                  <ol class="chamfer relative flex flex-1 flex-col border border-line bg-surface">
                    <li
                      v-for="m in top"
                      :key="m.id"
                      class="relative isolate flex min-h-18 flex-1 items-center justify-between gap-3 overflow-hidden border-b border-line pr-5 pl-4 [text-shadow:0_1px_8px_rgb(0_0_0/0.9)] last:border-b-0"
                    >
                      <MapRowArt :name="m.name" :image-url="m.imageUrl" />
                      <span class="min-w-0">
                        <span class="block truncate font-heading text-2xl leading-tight uppercase">{{ m.name }}</span>
                        <span class="block truncate text-xs text-text/80">{{ m.mode }}</span>
                      </span>
                      <span class="tnum shrink-0 text-xl font-bold">{{ formatRecord(m.record) }}</span>
                    </li>
                  </ol>
                </section>
              </div>

              <section v-if="team.description" aria-labelledby="team-about">
                <h2 id="team-about" class="eyebrow-line mb-3 text-muted">About</h2>
                <p class="max-w-3xl whitespace-pre-line break-words text-muted">{{ team.description }}</p>
              </section>
            </div>

            <div v-else-if="active === 'matches'" class="flex flex-col gap-8">
              <UiEmptyState v-if="!upcoming.length && !results.length" title="No matches yet" description="This team's matches show up here once the schedule is out." />
              <section v-if="upcoming.length" aria-labelledby="team-upcoming">
                <h2 id="team-upcoming" class="eyebrow-line mb-3 text-muted">Upcoming</h2>
                <div class="grid grid-cols-1 gap-3 md:grid-cols-2 lg:grid-cols-3">
                  <MatchCard v-for="m in upcoming" :key="m.id" :match="m" />
                </div>
              </section>
              <section v-if="results.length" aria-labelledby="team-results">
                <h2 id="team-results" class="eyebrow-line mb-3 text-muted">Results</h2>
                <div class="chamfer relative border border-line bg-surface">
                  <TeamResults :matches="results" :team-id="team.id" />
                </div>
              </section>
            </div>

            <TeamStatsPanel v-else :modes="modes" :players="playerStats" :playoff-players="playoffPlayerStats" />
          </template>
        </UiTabs>
      </div>
    </template>
  </div>
</template>
