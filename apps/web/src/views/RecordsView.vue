<script setup lang="ts">
import { computed } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import PageHeader from '@/components/layout/PageHeader.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import { useReady } from '@/composables/useReady'
import { useLeaderboardSeasons, useLeagueRecords } from '@/composables/useStats'
import { recordBoards, teamBoards, type RecordBoard } from '@/lib/records'

const route = useRoute()
const router = useRouter()
/** ?season=<id>, or every season. */
const season = computed(() => (typeof route.query.season === 'string' && route.query.season ? route.query.season : null))
const seasonModel = computed({
  get: () => season.value ?? '',
  set: (v: string) => void router.replace({ query: v ? { season: v } : {} }),
})
const { seasons, loading: seasonsLoading } = useLeaderboardSeasons()
const { records, loading, failed } = useLeagueRecords(season)
const ready = useReady(() => loading.value || seasonsLoading.value)

const allTime = computed(() => !season.value)
const options = computed(() => [{ value: '', label: 'All time' }, ...seasons.value.map((s) => ({ value: s.id, label: s.name }))])
const players = computed(() => recordBoards(records.value, allTime.value))
const teams = computed(() => teamBoards(records.value, allTime.value))
/** The record holder of each player board, for the strip of headline records up top. */
const headline = computed(() =>
  players.value
    .filter((b) => ['kills_map', 'kills_match', 'kd_match', 'kd_total'].includes(b.key) && b.lines[0])
    .map((b) => ({ board: b, line: b.lines[0]! })),
)
const empty = (b: RecordBoard[]) => b.every((x) => !x.lines.length)
</script>

<template>
  <div>
    <PageHeader eyebrow="League" title="Records" description="The best games, seasons and runs in league history, from caster stats and confirmed results.">
      <template #actions>
        <div class="w-56"><UiSelect v-model="seasonModel" label="Season" hide-label :options="options" /></div>
      </template>
    </PageHeader>

    <UiLoadGate :ready="ready" class="mx-auto flex max-w-7xl flex-col gap-8 px-4 py-6 sm:px-6">
      <p v-if="failed" class="text-sm text-muted">Couldn't load the records. Refresh the page to try again.</p>
      <p v-else-if="empty(players) && empty(teams)" class="chamfer relative border border-line bg-surface px-4 py-3 text-sm text-muted sm:px-5">
        No records yet. They show up once matches are confirmed and casters enter player stats.
      </p>

      <template v-else>
        <!-- Headline records -->
        <section v-if="headline.length" aria-label="Headline records" class="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-4">
          <component
            :is="h.line.matchId ? 'RouterLink' : 'div'"
            v-for="h in headline"
            :key="h.board.key"
            :to="h.line.matchId ? `/matches/${h.line.matchId}` : undefined"
            class="chamfer card-accent texture-crack relative flex flex-col gap-1 border border-line bg-surface p-4"
            :class="h.line.matchId ? 'ring-focus hover:border-line-strong' : ''"
          >
            <span class="eyebrow text-muted">{{ h.board.title }}</span>
            <span class="tnum font-heading text-5xl leading-none">{{ h.line.value }}</span>
            <span class="mt-1 flex items-center gap-2 text-sm font-semibold">
              <UiAvatar :src="h.line.avatarUrl" :name="h.line.name" size="xs" decorative />
              <span class="truncate">{{ h.line.name }}</span>
            </span>
            <span class="truncate text-xs text-muted">{{ h.line.detail }}</span>
          </component>
        </section>

        <section v-for="group in [{ title: 'Players', boards: players }, { title: 'Teams', boards: teams }]" :key="group.title" :aria-labelledby="`rec-${group.title}`">
          <h2 :id="`rec-${group.title}`" class="eyebrow-line mb-3 text-muted">{{ group.title }}</h2>
          <div class="grid grid-cols-1 items-start gap-4 md:grid-cols-2 xl:grid-cols-3">
            <section v-for="b in group.boards" :key="b.key" class="chamfer relative border border-line bg-surface" :aria-labelledby="`rec-${b.key}`">
              <div class="flex items-baseline justify-between gap-3 border-b border-line px-4 py-3">
                <h3 :id="`rec-${b.key}`" class="font-heading text-lg leading-tight">{{ b.title }}</h3>
                <span class="eyebrow text-muted" aria-hidden="true">{{ b.unit }}</span>
              </div>
              <p v-if="!b.lines.length" class="px-4 py-3 text-sm text-muted">
                {{ b.key === 'kd_total' ? `Nobody has ${records.min_kd_maps} maps yet.` : 'Nothing yet.' }}
              </p>
              <ol v-else>
                <li v-for="l in b.lines" :key="l.key" class="flex items-center gap-3 border-b border-line px-4 py-2.5 text-sm last:border-b-0">
                  <span class="tnum w-4 shrink-0 text-center text-xs" :class="l.rank === 1 ? 'font-bold text-accent' : 'text-faint'">{{ l.rank }}</span>
                  <TeamLogo v-if="l.team" :tag="l.team.tag" :name="l.team.name" :logo-url="l.team.logoUrl" size="sm" decorative />
                  <UiAvatar v-else :src="l.avatarUrl" :name="l.name" size="sm" decorative />
                  <span class="min-w-0 flex-1">
                    <RouterLink v-if="l.to" :to="l.to" class="block truncate font-semibold link-hover">{{ l.name }}</RouterLink>
                    <span v-else class="block truncate font-semibold">{{ l.name }}</span>
                    <RouterLink v-if="l.matchId" :to="`/matches/${l.matchId}`" class="block truncate text-xs text-muted link-hover">{{ l.detail }}</RouterLink>
                    <span v-else class="block truncate text-xs text-muted">{{ l.detail }}</span>
                  </span>
                  <span class="tnum shrink-0 text-lg font-semibold" :class="l.rank === 1 ? 'text-text' : 'text-text/80'">{{ l.value }}</span>
                </li>
              </ol>
            </section>
          </div>
        </section>
        <p class="text-xs text-muted">
          Regular season only: playoff stats are kept apart. K/D needs {{ records.min_kd_maps }}+ maps; a match K/D needs 2+ maps.
          Players hidden from the leaderboards aren't listed.
        </p>
      </template>
    </UiLoadGate>
  </div>
</template>
