<script setup lang="ts">
import { site } from '@/config/site'
import { computed, ref, watch } from 'vue'
import AwardWinnerCard from '@/components/awards/AwardWinnerCard.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import LeaderCard from './LeaderCard.vue'
import MatchCard from '@/components/match/MatchCard.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import type { MatchCardData } from '@/composables/useMatches'
import { useAwardSeasons, useAwardWinners } from '@/composables/useAwards'
import { useReady } from '@/composables/useReady'
import { useDivisions, useLeaderboards, useStandings } from '@/composables/useStats'
import { formatKd, formatWinPct } from '@/lib/leaderboard'
import { winnersByAward } from '@/lib/awards'
import { featuredMatches, playoffSeeds } from '@/lib/seasonHub'
import { useAuthStore } from '@/stores/auth'

/** The season at a glance: the matches that matter now, the table and the stat leaders. */
const props = defineProps<{ seasonId: string; matches: MatchCardData[]; playoffTeams: number }>()

const auth = useAuthStore()
// Season 2 on: one division's table at a time (the viewer's own first); one division = the whole league.
const { divisions, multi, loading: divisionsLoading } = useDivisions(() => props.seasonId)
const division = ref('')
watch(
  divisions,
  (d) => {
    const mine = auth.team?.seasonId === props.seasonId ? auth.team?.divisionId : null
    division.value = d.find((x) => x.id === mine)?.id ?? d[0]?.id ?? ''
  },
  { immediate: true },
)
const divisionTabs = computed(() => divisions.value.map((d) => ({ value: d.id, label: d.name })))
const { rows, playoffsStarted, loading } = useStandings(() => props.seasonId, () => (multi.value ? division.value || null : null))
const { boards, loading: boardsLoading } = useLeaderboards(() => props.seasonId, 3)
// Season awards: a call to vote while it's open, then the winners.
const { seasons: awardSeasons, loading: awardSeasonsLoading } = useAwardSeasons()
const voting = computed(() => awardSeasons.value.some((s) => s.season_id === props.seasonId && s.status === 'open'))
const { winners, loading: winnersLoading } = useAwardWinners({ seasonId: () => props.seasonId })
const awards = computed(() => winnersByAward(winners.value.filter((w) => w.category !== 'all_hsl')))
const ready = useReady(() => loading.value || boardsLoading.value || divisionsLoading.value || awardSeasonsLoading.value || winnersLoading.value)

const featured = computed(() => featuredMatches(props.matches))
const seeds = computed(() => playoffSeeds(props.matches))
const leaders = computed(() => [
  { title: 'K/D', rows: boards.value.kd, value: (r: { kd: number | null }) => formatKd(r.kd) },
  { title: 'Kills', rows: boards.value.kills, value: (r: { kills: number | null }) => String(r.kills ?? 0) },
  { title: 'Map wins', rows: boards.value.win_pct, value: (r: { win_pct: number | null }) => formatWinPct(r.win_pct) },
])
/** The playoff line only means something when some teams miss out, and until playoff results count too. */
const cutoff = computed(() => (!site.playoffsTbd && !playoffsStarted.value && rows.value.length > props.playoffTeams ? props.playoffTeams : 0))
</script>

<template>
  <UiLoadGate :ready="ready" label="Loading the season…" class="grid grid-cols-1 items-start gap-8 lg:grid-cols-[1fr_22rem] lg:gap-6">
    <div class="flex min-w-0 flex-col gap-8">
      <section v-if="voting" class="chamfer card-accent texture-crack relative flex flex-wrap items-center justify-between gap-4 border border-line bg-surface p-5" aria-labelledby="awards-vote">
        <div>
          <h2 id="awards-vote" class="font-heading text-2xl">Vote for the season awards</h2>
          <p class="text-sm text-muted">Everyone who played a map this season gets a ballot.</p>
        </div>
        <UiButton to="/awards" variant="accent">Vote</UiButton>
      </section>
      <section v-else-if="awards.length" aria-labelledby="awards-title">
        <div class="mb-3 flex items-center justify-between gap-3">
          <h2 id="awards-title" class="eyebrow-line text-muted">Season awards</h2>
          <RouterLink :to="`/awards?season=${seasonId}`" class="link text-sm">All awards</RouterLink>
        </div>
        <ul class="grid grid-cols-2 gap-3 sm:grid-cols-3">
          <li v-for="a in awards" :key="a.key" class="min-w-0"><AwardWinnerCard :winner="a.winners[0]!" :label="a.label" /></li>
        </ul>
      </section>

      <section v-if="featured" aria-labelledby="featured-title">
        <div class="mb-3 flex items-center justify-between gap-3">
          <h2 id="featured-title" class="eyebrow-line text-muted">{{ featured.title }}</h2>
          <RouterLink :to="{ hash: `#${featured.tab}` }" class="link text-sm">{{ featured.tab === 'bracket' ? 'Full bracket' : 'All matches' }}</RouterLink>
        </div>
        <ul class="grid grid-cols-1 gap-3 sm:grid-cols-2">
          <li
            v-for="(m, i) in featured.matches"
            :key="m.id"
            class="min-w-0"
            :class="featured.matches.length % 2 && i === 0 ? 'sm:col-span-2' : ''"
          ><MatchCard :match="m" :seeds="seeds" /></li>
        </ul>
      </section>

      <section v-if="boards.kd.length" aria-labelledby="leaders-title">
        <div class="mb-3 flex items-center justify-between gap-3">
          <h2 id="leaders-title" class="eyebrow-line text-muted">Season leaders</h2>
          <RouterLink to="/leaderboard" class="link text-sm">Full leaderboard</RouterLink>
        </div>
        <div class="grid grid-cols-1 gap-3 sm:grid-cols-3">
          <LeaderCard v-for="l in leaders" :key="l.title" :title="l.title" :rows="l.rows" :value="l.value" />
        </div>
      </section>
    </div>

    <section v-if="rows.length" aria-labelledby="table-title">
      <div class="mb-3 flex items-center justify-between gap-3">
        <h2 id="table-title" class="eyebrow-line text-muted">Standings</h2>
        <RouterLink :to="{ hash: '#standings' }" class="link text-sm">Full table</RouterLink>
      </div>
      <UiTabs v-if="multi" v-model="division" :tabs="divisionTabs" label="Division" variant="pill" class="mb-3" />
      <ol class="chamfer relative border border-line bg-surface">
        <template v-for="(r, i) in rows" :key="r.team_id">
          <li v-if="cutoff && i === cutoff" class="flex items-center gap-3 px-4 py-1.5 text-xs text-muted" aria-hidden="true">
            <span class="h-px flex-1 bg-line-strong" />Top {{ cutoff }} make the playoffs<span class="h-px flex-1 bg-line-strong" />
          </li>
          <li :class="i && i !== cutoff ? 'border-t border-line' : ''">
            <RouterLink
              :to="`/teams/${r.team_id}`"
              class="ring-focus flex min-h-13 items-center gap-3 px-4 py-2 hover:bg-surface-2"
              :class="auth.team?.id === r.team_id ? 'bg-surface-2 shadow-[inset_2px_0_0_var(--color-text)]' : ''"
            >
              <span class="tnum w-5 text-sm" :class="cutoff && i >= cutoff ? 'text-faint' : 'text-text'">{{ r.rank }}</span>
              <TeamLogo :tag="r.tag" :name="r.name" :logo-url="r.logo_url" size="sm" decorative />
              <span class="min-w-0 flex-1 truncate text-sm font-semibold" :class="cutoff && i >= cutoff ? 'text-muted' : ''">{{ r.name }}<span v-if="auth.team?.id === r.team_id" class="sr-only"> (your team)</span></span>
              <!-- Last five, oldest first. -->
              <span v-if="r.last5.length" class="flex items-center gap-0.5" role="img" :aria-label="`Last ${r.last5.length}, newest first: ${r.last5.join(' ')}`">
                <span v-for="(x, j) in [...r.last5].reverse()" :key="j" class="h-3.5 w-1.5" :class="x === 'W' ? 'bg-win' : 'bg-loss/60'" />
              </span>
              <span class="tnum w-10 text-right text-sm font-bold">{{ r.wins }}–{{ r.losses }}</span>
            </RouterLink>
          </li>
        </template>
      </ol>
    </section>
  </UiLoadGate>
</template>
