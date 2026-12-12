<script setup lang="ts">
import UiLoader from '@/components/ui/UiLoader.vue'
import CardBackdrop from '@/components/cards/CardBackdrop.vue'
import { resolveCallingCard } from '@/composables/useCallingCards'
import { computed, ref, watch } from 'vue'
import { Check, Copy } from 'lucide-vue-next'
import { useToast } from '@/composables/useToast'
import { useRoute } from 'vue-router'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCard from '@/components/ui/UiCard.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiSortHeader from '@/components/ui/UiSortHeader.vue'
import { useReady } from '@/composables/useReady'
import PlatformBadge from '@/components/ui/PlatformBadge.vue'
import PlayerRankStrip from '@/components/players/PlayerRankStrip.vue'
import RankBadge from '@/components/players/RankBadge.vue'
import AchievementShowcase from '@/components/achievements/AchievementShowcase.vue'
import LevelBadge from '@/components/achievements/LevelBadge.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import KdTrendChart from '@/components/players/KdTrendChart.vue'
import { useAchievements } from '@/composables/useAchievements'
import { usePlayer } from '@/composables/useDirectory'
import { useEightsPlayerCard } from '@/composables/useEights'
import { usePlayerBreakdown, usePlayerStats } from '@/composables/useStats'
import { site } from '@/config/site'
import { bestBy, formatKd, percent, type NamedLine } from '@/lib/playerStats'
import { profileColorVar, SOCIALS } from '@/lib/profileExtras'
import { copyText } from '@/lib/clipboard'
import { kdValue, sortRows, type SortState } from '@/lib/tableSort'
import { useAuthStore } from '@/stores/auth'

const auth = useAuthStore()
const toast = useToast()
const copied = ref(false)
let copiedTimer: ReturnType<typeof setTimeout> | undefined
/** Click the Activision ID to copy it (for adding the player in game). */
async function copyActivisionId(id: string) {
  if (!(await copyText(id))) {
    toast.error(`Couldn't copy. Select it by hand: ${id}`)
    return
  }
  toast.success(`Copied ${id}`)
  copied.value = true
  clearTimeout(copiedTimer)
  copiedTimer = setTimeout(() => (copied.value = false), 2000)
}

const route = useRoute()
const id = computed(() => (typeof route.params.id === 'string' ? route.params.id : null))
const { player, rank, extras, freeAgentPost, loading } = usePlayer(id)
// The role they set under Customize, else the one on their free agent post.
const mainRole = computed(() => extras.value?.mainRole ?? freeAgentPost.value?.role ?? null)
const { rows: seasons, history, loading: statsLoading } = usePlayerStats(id)
const current = computed(() => seasons.value[0] ?? null)
// Career totals, modes and maps across every season; the trend is this season's weeks.
const { breakdown: career, loading: careerLoading } = usePlayerBreakdown(id)
const { breakdown: thisSeason, loading: seasonLoading } = usePlayerBreakdown(id, () => current.value?.season_id ?? null)
const { card: eightsCard, loading: eightsLoading, failed: eightsFailed } = useEightsPlayerCard(id)
const { achievements, level, loading: achievementsLoading, failed: achievementsFailed } = useAchievements(id)
const ready = useReady(
  () => loading.value || statsLoading.value || careerLoading.value || seasonLoading.value || eightsLoading.value || achievementsLoading.value,
)

const callingCard = computed(() => resolveCallingCard(extras.value?.callingCard))
const accent = computed(() => profileColorVar(extras.value?.color))
const headerStyle = computed(() => ({
  borderTopColor: accent.value,
  backgroundImage: `linear-gradient(180deg, color-mix(in srgb, ${accent.value} 14%, transparent), transparent 70%)`,
}))
const socials = computed(() =>
  SOCIALS.flatMap((s) => {
    const handle = extras.value?.socials[s.key]
    return handle ? [{ key: s.key, label: s.label, handle, url: s.url(handle) }] : []
  }),
)
const record = computed(() => career.value.career)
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
const groupRows = (title: string, rows: NamedLine[]) => sortRows(rows, groupSort.value[title] ?? null, lineGetters).slice(0, 8)

const roleLabel = computed(() => {
  const p = player.value
  if (!p?.team) return ''
  if (p.isCaptain) return 'Captain'
  if (p.isCoCaptain) return 'Co-captain'
  return p.teamRole === 'sub' ? 'Sub' : 'Starter'
})

watch(player, (p) => {
  if (p) document.title = `${p.name} · ${site.shortName}`
})

const statSlots = computed(() => {
  const s = current.value
  return [
    { label: 'K/D', value: s?.kd != null ? Number(s.kd).toFixed(2) : '—' },
    { label: 'Kills', value: s ? String(s.kills) : '—' },
    { label: 'Win %', value: s ? `${Number(s.win_pct).toFixed(1)}%` : '—' },
    { label: 'Maps played', value: s?.maps_played != null ? String(s.maps_played) : '—' },
  ]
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
      <!-- Equipped calling card fills the header; otherwise the profile color tint. -->
      <CardBackdrop
        as="section"
        :card="callingCard?.id"
        wash="soft"
        class="border-b border-t-4 border-line"
        :style="callingCard ? { borderTopColor: accent } : headerStyle"
        aria-labelledby="player-name"
      >
        <div class="mx-auto flex max-w-7xl flex-col gap-6 px-4 py-6 sm:flex-row sm:items-center sm:px-6 sm:py-8">
          <UiAvatar :src="player.avatarUrl" :name="player.name" size="lg" decorative />
          <div class="min-w-0 flex-1">
            <p class="eyebrow-line text-muted">Player</p>
            <h1 id="player-name" class="mt-1 truncate font-heading text-4xl sm:text-5xl">{{ player.name }}</h1>
            <!-- The name is the Discord name when signed in; then the Activision ID gets its own line. -->
            <p v-if="player.discordUsername && player.activisionId" class="mt-2 flex flex-wrap items-baseline gap-x-2 text-sm">
              <span class="eyebrow text-faint">Activision ID</span>
              <button
                type="button"
                class="group inline-flex min-w-0 items-center gap-1.5 text-left text-text hover:text-accent focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
                :title="copied ? 'Copied' : 'Copy Activision ID'"
                @click="copyActivisionId(player.activisionId)"
              >
                <span class="tnum break-all">{{ player.activisionId }}</span>
                <Check v-if="copied" class="size-3.5 shrink-0 text-win" aria-hidden="true" />
                <Copy v-else class="size-3.5 shrink-0 text-faint group-hover:text-accent" aria-hidden="true" />
                <span class="sr-only">{{ copied ? '(copied)' : '(copy)' }}</span>
              </button>
            </p>
            <p class="mt-3 flex flex-wrap items-center gap-2 text-sm">
              <PlatformBadge :platform="player.platform" />
              <RankBadge :rank="rank?.rank" :exception-at="rank?.exceptionAt" />
              <UiBadge v-if="mainRole" variant="outline">{{ mainRole }}</UiBadge>
              <UiBadge v-if="player.banned" variant="loss">Banned</UiBadge>
              <UiBadge v-else-if="player.isFreeAgent" variant="win">Free agent</UiBadge>
            </p>
            <p v-if="extras?.bio" class="mt-4 max-w-2xl text-sm whitespace-pre-line text-text">{{ extras.bio }}</p>
            <ul v-if="socials.length" class="mt-4 flex flex-wrap gap-2" aria-label="Socials">
              <li v-for="s in socials" :key="s.key">
                <a
                  :href="s.url"
                  target="_blank"
                  rel="noopener noreferrer me"
                  class="inline-flex items-center gap-1.5 rounded-md border border-line bg-surface px-2.5 py-1 text-xs hover:border-line-strong link-hover focus-visible:outline-2 focus-visible:outline-accent"
                >
                  <span class="font-medium">{{ s.label }}</span>
                  <span class="text-muted">{{ s.key === 'twitch' ? s.handle : '@' + s.handle }}</span>
                  <span class="sr-only">(opens in a new tab)</span>
                </a>
              </li>
            </ul>
          </div>
        </div>
        <PlayerRankStrip v-if="level || !eightsFailed" :card="eightsCard" :hide-rank="eightsFailed">
          <div v-if="level" class="sm:w-64"><LevelBadge :level="level.level" :progress="level" /></div>
        </PlayerRankStrip>
      </CardBackdrop>

      <div class="mx-auto grid grid-cols-1 max-w-7xl gap-6 px-4 py-6 sm:px-6 lg:grid-cols-[20rem_1fr]">
        <AchievementShowcase v-if="!achievementsFailed" class="lg:col-span-2" :achievements="achievements" :player-id="player.id" :own="auth.user?.id === player.id" />
        <div class="flex flex-col gap-6">
        <UiCard eyebrow="This season" title="Team">
          <RouterLink v-if="player.team" :to="`/teams/${player.team.id}`" class="flex items-center gap-3 link-hover">
            <TeamLogo :tag="player.team.tag" :name="player.team.name" :logo-url="player.team.logoUrl" decorative />
            <span class="min-w-0">
              <span class="block truncate font-medium">{{ player.team.name }}</span>
              <span class="text-xs text-muted">{{ roleLabel }}</span>
            </span>
          </RouterLink>
          <p v-else class="text-sm text-muted">
            {{ player.isFreeAgent ? 'Free agent, looking for a team.' : 'Not on a team.' }}
            <RouterLink v-if="player.isFreeAgent" to="/free-agents" class="link">See free agents</RouterLink>
          </p>
        </UiCard>
        <UiCard v-if="freeAgentPost" eyebrow="Free agent" title="Looking for a team">
          <dl class="flex flex-col gap-3 text-sm">
            <div v-if="freeAgentPost.role">
              <dt class="eyebrow text-muted">Role</dt>
              <dd class="mt-0.5">{{ freeAgentPost.role }}</dd>
            </div>
            <div v-if="freeAgentPost.availability">
              <dt class="eyebrow text-muted">Availability</dt>
              <dd class="mt-0.5 whitespace-pre-line">{{ freeAgentPost.availability }}</dd>
            </div>
            <div v-if="freeAgentPost.note">
              <dt class="eyebrow text-muted">About</dt>
              <dd class="mt-0.5 whitespace-pre-line">{{ freeAgentPost.note }}</dd>
            </div>
          </dl>
          <p class="mt-3 text-xs text-muted">Posted <LeagueTime :iso="freeAgentPost.updatedAt" /></p>
        </UiCard>
        <UiCard eyebrow="All seasons" title="Career">
          <p v-if="!record.matches" class="text-sm text-muted">No league matches yet.</p>
          <template v-else>
            <dl class="grid grid-cols-2 gap-4 text-sm">
              <div>
                <dt class="eyebrow text-muted">Record</dt>
                <dd class="tnum mt-0.5 font-heading text-2xl">{{ record.wins }}–{{ record.losses }}</dd>
              </div>
              <div>
                <dt class="eyebrow text-muted">Win rate</dt>
                <dd class="tnum mt-0.5 font-heading text-2xl">{{ percent(record.wins, record.wins + record.losses) }}</dd>
              </div>
              <div>
                <dt class="eyebrow text-muted">K/D</dt>
                <dd class="tnum mt-0.5 font-heading text-2xl">{{ formatKd(record.kills, record.deaths) }}</dd>
              </div>
              <div>
                <dt class="eyebrow text-muted">Match MVPs</dt>
                <dd class="tnum mt-0.5 font-heading text-2xl">{{ record.mvps }}</dd>
              </div>
              <div>
                <dt class="eyebrow text-muted">Maps won</dt>
                <dd class="tnum mt-0.5">{{ record.map_wins }} of {{ record.maps }}</dd>
              </div>
              <div>
                <dt class="eyebrow text-muted">Seasons</dt>
                <dd class="tnum mt-0.5">{{ record.seasons }}</dd>
              </div>
            </dl>
            <p class="mt-3 text-xs text-muted">Stats are entered by the league's casters. MVP means the best K/D in the match across both teams (2+ maps). Preseason doesn't count.</p>
            <div v-if="career.best_match" class="mt-4 border-t border-line pt-4 text-sm">
              <p class="eyebrow text-muted">Best match</p>
              <RouterLink :to="`/matches/${career.best_match.match_id}`" class="mt-1 block link-hover">
                <span class="tnum font-heading text-xl">{{ career.best_match.kills }}–{{ career.best_match.deaths }}</span>
                <span class="text-muted"> vs {{ career.best_match.opponent ?? 'Unknown' }}</span>
              </RouterLink>
              <p class="text-xs text-muted">
                {{ career.best_match.maps }} {{ career.best_match.maps === 1 ? 'map' : 'maps' }} ·
                <LeagueTime :iso="career.best_match.scheduled_at" />
              </p>
            </div>
          </template>
        </UiCard>
        </div>

        <div class="flex flex-col gap-6">
          <section aria-labelledby="stats-title">
            <h2 id="stats-title" class="eyebrow-line mb-3 text-muted">Season stats</h2>
            <dl class="chamfer relative grid grid-cols-2 overflow-hidden border border-line bg-line sm:grid-cols-4" style="gap: 1px">
              <div v-for="s in statSlots" :key="s.label" class="bg-surface p-4">
                <dt class="eyebrow text-muted">{{ s.label }}</dt>
                <dd class="tnum mt-1 font-heading text-2xl" :class="s.value === '—' ? 'text-faint' : ''">{{ s.value }}</dd>
              </div>
            </dl>
            <p class="mt-2 text-xs text-muted">
              <template v-if="current">
                {{ current.kills }} kills, {{ current.deaths }} deaths across {{ current.maps_played }} maps.
              </template>
              <template v-else>Stats fill in once matches are confirmed.</template>
            </p>
          </section>
          <UiCard v-if="thisSeason.weeks.length" eyebrow="This season" title="K/D by week">
            <KdTrendChart :weeks="thisSeason.weeks" :color="accent" />
          </UiCard>
          <!-- Stacked, with the same fixed column widths, so the two tables line up. -->
          <div v-if="career.modes.length" class="flex flex-col gap-6">
            <UiCard v-for="group in groups" :key="group.title" eyebrow="All seasons" :title="group.title">
              <table class="w-full table-fixed text-sm">
                <caption class="sr-only">{{ group.title }}: maps played, K/D, maps won and win percentage</caption>
                <thead>
                  <tr class="text-left text-xs text-muted">
                    <UiSortHeader v-model:sort="groupSort[group.title]" col="name" :label="group.title === 'Modes' ? 'Mode' : 'Map'" class="w-2/5 pb-3 font-normal" />
                    <UiSortHeader v-model:sort="groupSort[group.title]" col="maps" label="Played" numeric class="pb-3 pl-2 text-right font-normal" />
                    <UiSortHeader v-model:sort="groupSort[group.title]" col="kd" label="K/D" numeric class="pb-3 pl-2 text-right font-normal" />
                    <UiSortHeader v-model:sort="groupSort[group.title]" col="wins" label="Won" numeric class="hidden pb-3 pl-2 text-right font-normal sm:table-cell" />
                    <UiSortHeader v-model:sort="groupSort[group.title]" col="win" label="Win %" numeric class="pb-3 pl-2 text-right font-normal" />
                  </tr>
                </thead>
                <tbody>
                  <tr v-for="l in groupRows(group.title, group.rows)" :key="l.name" class="border-t border-line">
                    <th scope="row" class="py-2.5 pr-2 text-left font-medium">
                      {{ l.name }}<span v-if="group.best?.name === l.name" class="eyebrow ml-2 text-faint">best</span>
                    </th>
                    <td class="tnum py-2.5 pl-2 text-right">{{ l.maps }}</td>
                    <td class="tnum py-2.5 pl-2 text-right">{{ lineKd(l) }}</td>
                    <td class="tnum hidden py-2.5 pl-2 text-right sm:table-cell">{{ l.wins }}</td>
                    <td class="tnum py-2.5 pl-2 text-right">{{ percent(l.wins, l.maps) }}</td>
                  </tr>
                </tbody>
              </table>
            </UiCard>
          </div>
          <UiCard eyebrow="Matches" title="Match history">
            <p v-if="!history.length" class="text-sm text-muted">No matches played yet.</p>
            <ul v-else class="flex flex-col gap-3 text-sm">
              <li v-for="h in history" :key="h.matchId" class="flex flex-wrap items-center gap-3">
                <span
                  v-if="h.won !== null"
                  class="grid size-6 place-items-center font-heading text-xs"
                  :class="h.won ? 'bg-win-soft text-win' : 'bg-loss-soft text-loss'"
                  :aria-label="h.won ? 'Win' : 'Loss'"
                >{{ h.won ? 'W' : 'L' }}</span>
                <RouterLink :to="`/matches/${h.matchId}`" class="min-w-0 flex-1 truncate link-hover">vs {{ h.opponent }}</RouterLink>
                <span class="tnum text-xs text-muted">{{ h.kills }}–{{ h.deaths }} over {{ h.maps }} {{ h.maps === 1 ? 'map' : 'maps' }}</span>
                <span class="text-xs text-muted"><LeagueTime :iso="h.scheduledAt" /></span>
              </li>
            </ul>
          </UiCard>
        </div>
      </div>
    </template>
  </div>
</template>
