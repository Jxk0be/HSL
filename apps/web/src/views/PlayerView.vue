<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import AchievementShowcase from '@/components/achievements/AchievementShowcase.vue'
import LevelBadge from '@/components/achievements/LevelBadge.vue'
import MapRowArt from '@/components/maps/MapRowArt.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import KdTrendChart from '@/components/players/KdTrendChart.vue'
import PlayerHero from '@/components/players/PlayerHero.vue'
import BanNotice from '@/components/team/BanNotice.vue'
import PlayerRankStrip from '@/components/players/PlayerRankStrip.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import UiSortHeader from '@/components/ui/UiSortHeader.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import { useAwardWinners } from '@/composables/useAwards'
import { useAchievements } from '@/composables/useAchievements'
import { resolveCallingCard } from '@/composables/useCallingCards'
import { usePlayer } from '@/composables/useDirectory'
import { useEightsPlayerCard } from '@/composables/useEights'
import { useReady } from '@/composables/useReady'
import { useTeamBans } from '@/composables/useTeamBans'
import { usePlayerBreakdown, usePlayerStats } from '@/composables/useStats'
import { site } from '@/config/site'
import { awardLabel } from '@/lib/awards'
import { slotName } from '@/lib/bracket'
import { bestBy, formatKd, percent, type NamedLine } from '@/lib/playerStats'
import { profileColorVar, SOCIALS } from '@/lib/profileExtras'
import { kdValue, sortRows, type SortState } from '@/lib/tableSort'
import { useAuthStore } from '@/stores/auth'

const RECENT = 5

const auth = useAuthStore()
const route = useRoute()
const id = computed(() => (typeof route.params.id === 'string' ? route.params.id : null))
const { player, rank, extras, freeAgentPost, loading } = usePlayer(id)
const bans = useTeamBans()
const playerBan = computed(() => bans.playerBan(player.value?.id))
// The role they set under Customize, else the one on their free agent post.
const mainRole = computed(() => extras.value?.mainRole ?? freeAgentPost.value?.role ?? null)
// Regular-season and playoff lines are kept apart: playoffs never count toward the regular season.
const { rows: seasons, playoffRows: playoffSeasons, history, loading: statsLoading } = usePlayerStats(id)
const current = computed(() => seasons.value[0] ?? null)
// Career totals, modes and maps across every season; the trend is this season's weeks.
const { breakdown: career, loading: careerLoading } = usePlayerBreakdown(id)
const { breakdown: thisSeason, loading: seasonLoading } = usePlayerBreakdown(id, () => current.value?.season_id ?? null)
const { card: eightsCard, loading: eightsLoading, failed: eightsFailed } = useEightsPlayerCard(id)
const { achievements, level, loading: achievementsLoading, failed: achievementsFailed } = useAchievements(id)
const { winners: awards, loading: awardsLoading } = useAwardWinners({ userId: id })
const ready = useReady(
  () => loading.value || statsLoading.value || careerLoading.value || seasonLoading.value || eightsLoading.value || achievementsLoading.value || awardsLoading.value,
)

const isMe = computed(() => Boolean(player.value && auth.user?.id === player.value.id))
const callingCard = computed(() => resolveCallingCard(extras.value?.callingCard)?.id ?? null)
const accent = computed(() => profileColorVar(extras.value?.color))
const socials = computed(() =>
  SOCIALS.flatMap((s) => {
    const handle = extras.value?.socials[s.key]
    return handle ? [{ key: s.key, label: s.label, handle, url: s.url(handle) }] : []
  }),
)
const record = computed(() => career.value.career)

const team = computed(() => {
  const p = player.value
  if (!p?.team) return null
  const role = p.teamRole === 'manager' ? (p.isCaptain ? 'Captain · Manager' : 'Manager') : p.isCaptain ? 'Captain' : p.isCoCaptain ? 'Co-captain' : p.teamRole === 'sub' ? 'Sub' : 'Starter'
  return { id: p.team.id, name: p.team.name, tag: p.team.tag, logoUrl: p.team.logoUrl, role }
})

const heroStats = computed(() => {
  const s = current.value
  const r = record.value
  const out: { label: string; value: string; hint?: string }[] = [
    { label: 'K/D', value: s ? formatKd(s.kills, s.deaths) : '—', hint: s?.season_name },
    { label: 'Kills', value: s ? String(s.kills) : '—' },
    { label: 'Map win %', value: s ? `${Number(s.win_pct).toFixed(1)}%` : '—' },
    { label: 'Maps', value: s ? String(s.maps_played) : '—' },
  ]
  if (r.matches) {
    out.push({ label: 'Series', value: `${r.wins}–${r.losses}`, hint: 'career' })
    out.push({ label: 'MVPs', value: String(r.mvps) })
  }
  return out
})

const recent = computed(() => history.value.slice(0, RECENT))
/** Their maps with the most wins (career), for the Overview's map art list. */
const topMaps = computed(() =>
  [...career.value.maps]
    .filter((m) => m.maps > 0)
    .sort((a, b) => b.wins - a.wins || b.maps - a.maps || a.name.localeCompare(b.name))
    .slice(0, 4),
)

const seasonTables = computed(() =>
  [
    { key: 'regular', title: 'Regular season, by season', rows: seasons.value },
    { key: 'playoff', title: 'Playoffs, by season', rows: playoffSeasons.value },
  ].filter((t) => t.rows.length),
)
const playoffLabel = (slot: string | null) => slotName(slot) ?? 'Playoffs'

const groups = computed(() => [
  { title: 'Modes', rows: career.value.modes, best: bestBy(career.value.modes) },
  { title: 'Maps', rows: career.value.maps, best: bestBy(career.value.maps) },
])
const lineKd = (l: NamedLine) => formatKd(l.kills, l.deaths)
// One sort per table (Modes, Maps); the server's order until a header is clicked.
const groupSort = ref<Record<string, SortState | null>>({})
const lineGetters = {
  name: (l: NamedLine) => l.name,
  maps: (l: NamedLine) => l.maps,
  kd: (l: NamedLine) => kdValue(l.kills, l.deaths),
  wins: (l: NamedLine) => l.wins,
  win: (l: NamedLine) => (l.maps ? l.wins / l.maps : null),
}
const groupRows = (title: string, rows: NamedLine[]) => sortRows(rows, groupSort.value[title] ?? null, lineGetters)

type Tab = 'overview' | 'matches' | 'stats'
const tab = ref<Tab>('overview')
const tabs = [
  { value: 'overview' as const, label: 'Overview' },
  { value: 'matches' as const, label: 'Matches' },
  { value: 'stats' as const, label: 'Stats' },
]

watch(player, (p) => {
  if (p) document.title = `${p.name} · ${site.shortName}`
})
</script>

<template>
  <div>
    <UiLoader v-if="!ready" label="Loading player…" />
    <div v-else-if="!player" class="mx-auto max-w-3xl px-4 py-16 sm:px-6">
      <UiEmptyState title="Player not found" description="This player doesn't exist or hasn't set up their profile.">
        <UiButton to="/players" variant="secondary">All players</UiButton>
      </UiEmptyState>
    </div>

    <template v-else>
      <!-- The name is the Discord name when signed in; then the Activision ID gets its own line. -->
      <PlayerHero
        eyebrow="Player"
        :name="player.name"
        :avatar-url="player.avatarUrl"
        :calling-card="callingCard"
        :accent="accent"
        :activision-id="player.discordUsername ? player.activisionId : null"
        :platform="player.platform"
        :rank="rank?.rank"
        :rank-exception-at="rank?.exceptionAt"
        :main-role="mainRole"
        :team="team"
        :no-team="player.isFreeAgent ? null : 'Not on a team'"
        :bio="extras?.bio"
        :socials="socials"
        :stats="heroStats"
      >
        <template #badges>
          <UiBadge v-if="player.banned || playerBan" variant="loss">Banned</UiBadge>
          <UiBadge v-else-if="player.isFreeAgent" variant="win">Free agent</UiBadge>
          <RouterLink v-for="a in awards" :key="`${a.season_id}:${a.category}`" :to="`/awards?season=${a.season_id}`" class="ring-focus">
            <UiBadge variant="accent">{{ a.season_name }} {{ awardLabel(a.category) }}</UiBadge>
          </RouterLink>
        </template>
        <template #actions>
          <UiButton v-if="isMe" to="/profile" variant="secondary" size="sm">Edit profile</UiButton>
          <UiButton v-if="current" :to="`/recap/${current.season_id}/player/${player.id}`" variant="secondary" size="sm">Season recap</UiButton>
          <UiButton :to="{ path: '/compare', query: { a: player.id, ...(auth.user && !isMe ? { b: auth.user.id } : {}) } }" variant="secondary" size="sm">Compare</UiButton>
        </template>
        <PlayerRankStrip v-if="level || !eightsFailed" :card="eightsCard" :hide-rank="eightsFailed">
          <div v-if="level" class="sm:w-64"><LevelBadge :level="level.level" :progress="level" /></div>
        </PlayerRankStrip>
      </PlayerHero>

      <div class="mx-auto flex max-w-7xl flex-col gap-6 px-4 py-6 sm:px-6">
        <BanNotice v-if="playerBan" :ban="playerBan" kind="player" />
        <AchievementShowcase v-if="!achievementsFailed" :achievements="achievements" :player-id="player.id" :own="isMe" />

        <UiTabs v-model="tab" :tabs="tabs" label="Player sections" hash-sync>
          <template #default="{ active }">
            <!-- Overview: the season and recent form on the left, who they are and their career on the right. -->
            <div v-if="active === 'overview'" class="grid grid-cols-1 gap-8 lg:grid-cols-[1fr_22rem]">
              <div class="flex min-w-0 flex-col gap-8">
                <section aria-labelledby="player-trend">
                  <h2 id="player-trend" class="eyebrow-line mb-3 text-muted">K/D by week<template v-if="current"> · {{ current.season_name }}</template></h2>
                  <div class="chamfer relative border border-line bg-surface p-4 sm:p-5">
                    <KdTrendChart v-if="thisSeason.weeks.length" :weeks="thisSeason.weeks" :color="accent" />
                    <p v-else class="text-sm text-muted">The trend fills in once this season's matches are confirmed.</p>
                  </div>
                </section>

                <div class="grid grid-cols-1 gap-x-3 gap-y-8 md:grid-cols-2">
                  <section aria-labelledby="player-recent" class="flex flex-col">
                    <div class="mb-3 flex items-baseline justify-between gap-3">
                      <h2 id="player-recent" class="eyebrow-line text-muted">Latest matches</h2>
                      <button v-if="history.length > RECENT" type="button" class="link text-xs" @click="tab = 'matches'">All {{ history.length }}</button>
                    </div>
                    <div class="chamfer relative flex-1 border border-line bg-surface">
                      <p v-if="!recent.length" class="p-4 text-sm text-muted">No matches played yet.</p>
                      <ul v-else>
                        <li v-for="h in recent" :key="h.matchId" class="flex items-center gap-3 border-b border-line px-4 py-3 last:border-b-0">
                          <span
                            class="grid size-7 shrink-0 place-items-center font-heading text-sm"
                            :class="h.won === null ? 'bg-surface-3 text-faint' : h.won ? 'bg-win-soft text-win' : 'bg-loss-soft text-loss'"
                          >{{ h.won === null ? '–' : h.won ? 'W' : 'L' }}<span class="sr-only">{{ h.won === null ? '' : h.won ? ' win' : ' loss' }}</span></span>
                          <span class="min-w-0 flex-1">
                            <RouterLink :to="`/matches/${h.matchId}`" class="link-hover block truncate font-semibold">vs {{ h.opponent }}</RouterLink>
                            <span class="block text-xs text-muted"><template v-if="h.playoff"><span class="font-semibold text-accent">{{ playoffLabel(h.bracketSlot) }}</span> · </template><LeagueTime :iso="h.scheduledAt" /></span>
                          </span>
                          <span class="shrink-0 text-right">
                            <span class="tnum block font-bold">{{ formatKd(h.kills, h.deaths) }}</span>
                            <span class="tnum block text-xs text-muted">{{ h.kills }}–{{ h.deaths }}</span>
                          </span>
                        </li>
                      </ul>
                    </div>
                  </section>

                  <section aria-labelledby="player-maps" class="flex flex-col">
                    <h2 id="player-maps" class="eyebrow-line mb-3 text-muted">Most map wins</h2>
                    <p v-if="!topMaps.length" class="chamfer relative flex-1 border border-line bg-surface p-4 text-sm text-muted">No maps played yet.</p>
                    <ol v-else class="chamfer relative flex flex-1 flex-col border border-line bg-surface">
                      <li
                        v-for="m in topMaps"
                        :key="m.name"
                        class="relative isolate flex min-h-16 flex-1 items-center justify-between gap-3 overflow-hidden border-b border-line pr-5 pl-4 [text-shadow:0_1px_8px_rgb(0_0_0/0.9)] last:border-b-0"
                      >
                        <MapRowArt :name="m.name" />
                        <span class="min-w-0">
                          <span class="block truncate font-heading text-2xl leading-tight uppercase">{{ m.name }}</span>
                          <span class="tnum block text-xs text-text/80">{{ lineKd(m) }} K/D · {{ m.maps }} {{ m.maps === 1 ? 'map' : 'maps' }}</span>
                        </span>
                        <span class="tnum shrink-0 text-xl font-bold">{{ m.wins }}–{{ m.maps - m.wins }}</span>
                      </li>
                    </ol>
                  </section>
                </div>
              </div>

              <aside class="flex min-w-0 flex-col gap-8">
                <section v-if="freeAgentPost" aria-labelledby="player-fa">
                  <h2 id="player-fa" class="eyebrow-line mb-3 text-muted">Looking for a team</h2>
                  <dl class="chamfer card-accent relative flex flex-col gap-3 border border-line bg-surface p-4 text-sm [--card-accent:rgb(236_231_222/0.35)]">
                    <div v-if="freeAgentPost.role">
                      <dt class="eyebrow text-muted">Role</dt>
                      <dd class="mt-0.5">{{ freeAgentPost.role }}</dd>
                    </div>
                    <div v-if="freeAgentPost.availability">
                      <dt class="eyebrow text-muted">Availability</dt>
                      <dd class="mt-0.5 whitespace-pre-line break-words">{{ freeAgentPost.availability }}</dd>
                    </div>
                    <div v-if="freeAgentPost.note">
                      <dt class="eyebrow text-muted">About</dt>
                      <dd class="mt-0.5 whitespace-pre-line break-words">{{ freeAgentPost.note }}</dd>
                    </div>
                    <p class="text-xs text-muted">Posted <LeagueTime :iso="freeAgentPost.updatedAt" /></p>
                  </dl>
                </section>

                <section aria-labelledby="player-career">
                  <h2 id="player-career" class="eyebrow-line mb-3 text-muted">Career</h2>
                  <div class="chamfer relative border border-line bg-surface">
                    <p v-if="!record.matches" class="p-4 text-sm text-muted">No league matches yet.</p>
                    <template v-else>
                      <dl class="grid grid-cols-2 gap-px bg-line">
                        <div class="bg-surface p-4">
                          <dt class="eyebrow text-muted">Series</dt>
                          <dd class="tnum mt-1 text-2xl font-bold">{{ record.wins }}–{{ record.losses }}</dd>
                        </div>
                        <div class="bg-surface p-4">
                          <dt class="eyebrow text-muted">Series win %</dt>
                          <dd class="tnum mt-1 text-2xl font-bold">{{ percent(record.wins, record.wins + record.losses) }}</dd>
                        </div>
                        <div class="bg-surface p-4">
                          <dt class="eyebrow text-muted">K/D</dt>
                          <dd class="tnum mt-1 text-2xl font-bold">{{ formatKd(record.kills, record.deaths) }}</dd>
                        </div>
                        <div class="bg-surface p-4">
                          <dt class="eyebrow text-muted">Match MVPs</dt>
                          <dd class="tnum mt-1 text-2xl font-bold">{{ record.mvps }}</dd>
                        </div>
                        <div class="bg-surface p-4">
                          <dt class="eyebrow text-muted">Maps won</dt>
                          <dd class="tnum mt-1">{{ record.map_wins }} of {{ record.maps }}</dd>
                        </div>
                        <div class="bg-surface p-4">
                          <dt class="eyebrow text-muted">Seasons</dt>
                          <dd class="tnum mt-1">{{ record.seasons }}</dd>
                        </div>
                      </dl>
                      <RouterLink
                        v-if="career.best_match"
                        :to="`/matches/${career.best_match.match_id}`"
                        class="link-hover block border-t border-line p-4 text-sm"
                      >
                        <span class="eyebrow block text-muted">Best match</span>
                        <span class="mt-1 block">
                          <span class="tnum text-xl font-bold">{{ career.best_match.kills }}–{{ career.best_match.deaths }}</span>
                          <span class="text-muted"> vs {{ career.best_match.opponent ?? 'Unknown' }}</span>
                        </span>
                        <span class="block text-xs text-muted">
                          {{ career.best_match.maps }} {{ career.best_match.maps === 1 ? 'map' : 'maps' }} ·
                          <LeagueTime :iso="career.best_match.scheduled_at" />
                        </span>
                      </RouterLink>
                    </template>
                  </div>
                  <p class="mt-2 text-xs text-muted">
                    Regular season only: playoff stats are kept apart (Stats tab) and preseason doesn't count. Stats are entered by the league's casters.
                    MVP means the best K/D in the match across both teams (2+ maps).
                  </p>
                </section>
              </aside>
            </div>

            <!-- Matches: every match they have stats in. -->
            <div v-else-if="active === 'matches'">
              <UiEmptyState v-if="!history.length" title="No matches yet" description="Matches show up here once a caster enters stats for a confirmed match." />
              <div v-else class="chamfer relative overflow-x-auto border border-line bg-surface">
                <table class="w-full text-sm">
                  <caption class="sr-only">Match history: result, opponent, kills, deaths, K/D, maps and date</caption>
                  <thead>
                    <tr class="text-left text-xs text-muted">
                      <th scope="col" class="w-10 px-4 py-3 font-normal"><span class="sr-only">Result</span></th>
                      <th scope="col" class="px-2 py-3 font-normal">Opponent</th>
                      <th scope="col" class="px-2 py-3 text-right font-normal">K–D</th>
                      <th scope="col" class="px-2 py-3 text-right font-normal">K/D</th>
                      <th scope="col" class="hidden px-2 py-3 text-right font-normal sm:table-cell">Maps</th>
                      <th scope="col" class="hidden px-4 py-3 text-right font-normal md:table-cell">Date</th>
                    </tr>
                  </thead>
                  <tbody>
                    <tr v-for="h in history" :key="h.matchId" class="border-t border-line">
                      <td class="px-4 py-3">
                        <span
                          class="grid size-7 place-items-center font-heading text-sm"
                          :class="h.won === null ? 'bg-surface-3 text-faint' : h.won ? 'bg-win-soft text-win' : 'bg-loss-soft text-loss'"
                        >{{ h.won === null ? '–' : h.won ? 'W' : 'L' }}<span class="sr-only">{{ h.won === null ? '' : h.won ? ' win' : ' loss' }}</span></span>
                      </td>
                      <th scope="row" class="w-full max-w-0 px-2 py-3 text-left font-semibold">
                        <RouterLink :to="`/matches/${h.matchId}`" class="link-hover block truncate">vs {{ h.opponent }}</RouterLink>
                        <span v-if="h.playoff" class="block text-xs font-semibold text-accent">{{ playoffLabel(h.bracketSlot) }}</span>
                        <span class="block text-xs font-normal text-muted md:hidden"><LeagueTime :iso="h.scheduledAt" /></span>
                      </th>
                      <td class="tnum px-2 py-3 text-right">{{ h.kills }}–{{ h.deaths }}</td>
                      <td class="tnum px-2 py-3 text-right font-bold">{{ formatKd(h.kills, h.deaths) }}</td>
                      <td class="tnum hidden px-2 py-3 text-right sm:table-cell">{{ h.maps }}</td>
                      <td class="hidden px-4 py-3 text-right whitespace-nowrap text-muted md:table-cell"><LeagueTime :iso="h.scheduledAt" /></td>
                    </tr>
                  </tbody>
                </table>
              </div>
            </div>

            <!-- Stats: season by season, then modes and maps side by side. -->
            <div v-else class="flex flex-col gap-8">
              <UiEmptyState v-if="!seasonTables.length && !career.modes.length" title="No stats yet" description="Stats fill in once matches are confirmed and a caster has entered them." />
              <section v-for="t in seasonTables" :key="t.key" :aria-labelledby="`player-seasons-${t.key}`">
                <h2 :id="`player-seasons-${t.key}`" class="eyebrow-line mb-3 text-muted">{{ t.title }}</h2>
                <div class="chamfer relative overflow-x-auto border border-line bg-surface">
                  <table class="w-full text-sm">
                    <caption class="sr-only">{{ t.title }}: team, maps, kills, deaths, K/D and map win percentage</caption>
                    <thead>
                      <tr class="text-left text-xs text-muted">
                        <th scope="col" class="px-4 py-3 font-normal">Season</th>
                        <th scope="col" class="px-2 py-3 font-normal">Team</th>
                        <th scope="col" class="px-2 py-3 text-right font-normal">Maps</th>
                        <th scope="col" class="hidden px-2 py-3 text-right font-normal sm:table-cell">Kills</th>
                        <th scope="col" class="hidden px-2 py-3 text-right font-normal sm:table-cell">Deaths</th>
                        <th scope="col" class="px-2 py-3 text-right font-normal">K/D</th>
                        <th scope="col" class="px-4 py-3 text-right font-normal">Win %</th>
                      </tr>
                    </thead>
                    <tbody>
                      <tr v-for="s in t.rows" :key="s.season_id" class="border-t border-line">
                        <th scope="row" class="px-4 py-3 text-left font-semibold whitespace-nowrap">{{ s.season_name }}</th>
                        <td class="w-full max-w-0 px-2 py-3">
                          <RouterLink v-if="s.team_id" :to="`/teams/${s.team_id}`" class="link-hover block truncate">{{ s.team_name }}</RouterLink>
                          <span v-else class="text-faint">—</span>
                        </td>
                        <td class="tnum px-2 py-3 text-right">{{ s.maps_played }}</td>
                        <td class="tnum hidden px-2 py-3 text-right sm:table-cell">{{ s.kills }}</td>
                        <td class="tnum hidden px-2 py-3 text-right sm:table-cell">{{ s.deaths }}</td>
                        <td class="tnum px-2 py-3 text-right font-bold">{{ formatKd(s.kills, s.deaths) }}</td>
                        <td class="tnum px-4 py-3 text-right">{{ Number(s.win_pct).toFixed(1) }}%</td>
                      </tr>
                    </tbody>
                  </table>
                </div>
              </section>

              <div v-if="career.modes.length" class="grid grid-cols-1 gap-x-3 gap-y-8 lg:grid-cols-2">
                <section v-for="group in groups" :key="group.title" :aria-labelledby="`player-${group.title}`">
                  <h2 :id="`player-${group.title}`" class="eyebrow-line mb-3 text-muted">{{ group.title }} · regular season</h2>
                  <div class="chamfer relative border border-line bg-surface px-4">
                    <table class="w-full table-fixed text-sm">
                      <caption class="sr-only">{{ group.title }}: maps played, K/D, maps won and win percentage</caption>
                      <thead>
                        <tr class="text-left text-xs text-muted">
                          <UiSortHeader v-model:sort="groupSort[group.title]" col="name" :label="group.title === 'Modes' ? 'Mode' : 'Map'" class="w-2/5 py-3 font-normal" />
                          <UiSortHeader v-model:sort="groupSort[group.title]" col="maps" label="Played" numeric class="py-3 pl-2 text-right font-normal" />
                          <UiSortHeader v-model:sort="groupSort[group.title]" col="kd" label="K/D" numeric class="py-3 pl-2 text-right font-normal" />
                          <UiSortHeader v-model:sort="groupSort[group.title]" col="wins" label="Won" numeric class="hidden py-3 pl-2 text-right font-normal sm:table-cell" />
                          <UiSortHeader v-model:sort="groupSort[group.title]" col="win" label="Win %" numeric class="py-3 pl-2 text-right font-normal" />
                        </tr>
                      </thead>
                      <tbody>
                        <tr v-for="l in groupRows(group.title, group.rows)" :key="l.name" class="border-t border-line">
                          <th scope="row" class="truncate py-2.5 pr-2 text-left font-medium">
                            {{ l.name }}<span v-if="group.best?.name === l.name" class="eyebrow ml-2 text-accent">best</span>
                          </th>
                          <td class="tnum py-2.5 pl-2 text-right">{{ l.maps }}</td>
                          <td class="tnum py-2.5 pl-2 text-right">{{ lineKd(l) }}</td>
                          <td class="tnum hidden py-2.5 pl-2 text-right sm:table-cell">{{ l.wins }}</td>
                          <td class="tnum py-2.5 pl-2 text-right">{{ percent(l.wins, l.maps) }}</td>
                        </tr>
                      </tbody>
                    </table>
                  </div>
                </section>
              </div>
            </div>
          </template>
        </UiTabs>
      </div>
    </template>
  </div>
</template>
