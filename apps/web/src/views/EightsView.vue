<script setup lang="ts">
import { computed, ref } from 'vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import UiCard from '@/components/ui/UiCard.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiCountdown from '@/components/ui/UiCountdown.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import { useReady } from '@/composables/useReady'
import DiscordGlyph from '@/components/brand/DiscordGlyph.vue'
import { TEAM_METHOD_LABELS, useEights, useEightsQueueAdmin, type EightsMatch, type QueuedPlayer } from '@/composables/useEights'
import { formatLocalTime } from '@/lib/time'
import { assignTiers } from '@/lib/eightsTiers'
import { DEFAULT_EIGHTS_SORT, nextEightsSort, sortEightsRows, type EightsSort, type EightsSortKey } from '@/lib/eightsLeaderboard'
import EightsQueueControls from '@/components/eights/EightsQueueControls.vue'
import EightsTierMark from '@/components/eights/EightsTierMark.vue'
import EightsTiersPanel from '@/components/eights/EightsTiersPanel.vue'
import { useToast } from '@/composables/useToast'
import { useAuthStore } from '@/stores/auth'
import { site } from '@/config/site'

const { state, loading, error, reload } = useEights()
const auth = useAuthStore()
const toast = useToast()
const { players: queuePlayers, busy: queueBusy, remove: removeQueued, clear: clearQueue } = useEightsQueueAdmin(() => auth.isAdmin, state, reload)
async function onRemoveQueued(p: QueuedPlayer) {
  const res = await removeQueued(p.user_id)
  if (res?.ok) toast.success(`${p.name} is out of the queue.`)
  else if (res) toast.error(res.message)
}
async function onClearQueue() {
  const res = await clearQueue()
  if (res?.ok) toast.success('The 8s queue is cleared.')
  else if (res) toast.error(res.message)
}
// Latched: later reloads (after an action, realtime) keep the content instead of re-showing the loader.
const ready = useReady(() => loading.value)
const queued = computed(() => Math.min(state.value?.queue_count ?? 0, 8))
const ranked = computed(() => (state.value?.leaderboard ?? []).filter((l) => l.ranked))
const unranked = computed(() => (state.value?.leaderboard ?? []).filter((l) => !l.ranked))
const minGames = computed(() => state.value?.min_games ?? 1)
const tiers = computed(() => assignTiers(state.value?.leaderboard ?? []))
const tierOf = (userId: string) => tiers.value.tiers.get(userId) ?? null

// Sortable columns; # stays the Elo rank whatever the sort.
const sort = ref<EightsSort>({ ...DEFAULT_EIGHTS_SORT })
const sortedRanked = computed(() => sortEightsRows(ranked.value, sort.value))
const eloRank = computed(() => new Map(ranked.value.map((l, i) => [l.user_id, i + 1])))
const lbColumns: { key: EightsSortKey; label: string; class: string }[] = [
  { key: 'name', label: 'Player', class: 'text-left' },
  { key: 'rating', label: 'Elo', class: 'text-right' },
  { key: 'win_pct', label: 'Win %', class: 'pl-2 text-right' },
  { key: 'wl', label: 'W–L', class: 'pl-2 text-right' },
]
const ariaSort = (key: EightsSortKey) => (sort.value.key !== key ? 'none' : sort.value.dir === 'asc' ? 'ascending' : 'descending')
const toggleSort = (key: EightsSortKey) => (sort.value = nextEightsSort(sort.value, key))
const gamesText = computed(() => `${minGames.value} confirmed ${minGames.value === 1 ? 'game' : 'games'}`)

const statusLabel = (m: EightsMatch) =>
  m.status === 'voting'
    ? m.vote_stage === 'format'
      ? 'Bo1 / Bo3 & team vote'
      : m.best_of === 1
        ? 'Bo1 · mode vote'
        : 'Team & mode vote'
    : m.status === 'drafting'
      ? 'Captains draft'
      : 'Live'
const isBo3 = (m: EightsMatch) => m.best_of === 3 && (m.maps?.length ?? 0) > 0
const bo3Order = computed(() => (state.value?.bo3_modes.length ? state.value.bo3_modes.join(' → ') : 'Hardpoint → S&D → Hijack'))
const signed = (n: number) => (n > 0 ? `+${n}` : n < 0 ? `−${Math.abs(n)}` : '±0')
const side = (m: EightsMatch, t: 'a' | 'b') => ({
  players: t === 'a' ? m.team_a : m.team_b,
  rating: t === 'a' ? m.rating_a : m.rating_b,
  change: t === 'a' ? m.change_a : m.change_b,
  captain: t === 'a' ? m.captain_a : m.captain_b,
})
</script>

<template>
  <div>
    <PageHeader
      eyebrow="8s"
      title="Pick-up 4v4s"
      description="Casual 4v4s between league nights. Join the queue in Discord: at 8 players the lobby votes Best of 1 or Best of 3 and how teams are made (Balanced by Elo, Random, or Captains who draft). A Best of 1 then votes the mode; a Best of 3 plays a fixed mode order with a random map for each. Wins move your Elo. Anyone with a linked account and an Activision ID can play."
    >
      <template #actions>
        <a
          :href="site.discordEightsUrl"
          target="_blank"
          rel="noopener noreferrer"
          class="chamfer chamfer-sm ring-focus relative inline-flex h-11 items-center gap-2 bg-discord px-4 font-heading tracking-wide text-white uppercase [--chamfer-line:var(--color-discord)] hover:brightness-110"
        >
          <DiscordGlyph class="size-4" />Join in Discord<span class="sr-only"> (opens in a new tab)</span>
        </a>
      </template>
    </PageHeader>

    <div class="mx-auto flex max-w-7xl flex-col gap-8 px-4 py-6 sm:px-6">
      <UiLoader v-if="!ready" />
      <p v-else-if="error" role="alert" class="text-loss">{{ error }}</p>
      <template v-else-if="state">
        <!-- Queue meter -->
        <UiCard accent="neutral" striped as="section" aria-labelledby="queue-title">
          <div class="flex flex-wrap items-end justify-between gap-3">
            <h2 id="queue-title" class="eyebrow-line text-faint">Queue</h2>
            <p class="tnum font-heading text-4xl">{{ queued }}<span class="text-faint"> / 8</span></p>
          </div>
          <div class="mt-4 grid grid-cols-8 gap-1.5" role="meter" :aria-valuenow="queued" aria-valuemin="0" aria-valuemax="8" aria-label="Players in the queue">
            <span v-for="i in 8" :key="i" class="h-3" :class="i <= queued ? 'bg-brand' : 'bg-track'" />
          </div>
          <EightsQueueControls v-if="queuePlayers?.length" :players="queuePlayers" :busy="queueBusy" @remove="onRemoveQueued" @clear="onClearQueue" />
          <p v-else-if="state.queue.length" class="mt-4 text-sm text-muted">In the queue: <span class="text-text">{{ state.queue.join(', ') }}</span></p>
          <p class="mt-2 text-xs text-muted">Spots expire after 2 hours. This page refreshes every 15 seconds.</p>
        </UiCard>

        <!-- Live -->
        <section v-if="state.live.length" aria-labelledby="live8-title">
          <h2 id="live8-title" class="eyebrow-line mb-3 text-faint">Live now</h2>
          <ul class="grid grid-cols-1 gap-4 md:grid-cols-2">
            <li v-for="m in state.live" :key="m.id">
              <UiCard striped accent="neutral">
                <div class="flex flex-wrap items-center justify-between gap-2">
                  <p class="font-heading text-xl">8s #{{ m.number }}</p>
                  <UiBadge :variant="m.status === 'live' ? 'live' : 'accent'">{{ statusLabel(m) }}</UiBadge>
                </div>
                <p v-if="m.status === 'voting' && m.vote_ends_at" class="mt-2 text-sm text-muted">
                  Vote closes in <UiCountdown :to="m.vote_ends_at" compact ended-label="now" />
                </p>
                <p v-if="m.status === 'voting' && m.vote_stage === 'format'" class="mt-1 text-xs text-muted">
                  Best of 3 plays {{ bo3Order }}, first to 2 maps.
                </p>
                <template v-else-if="m.status !== 'voting'">
                  <ol v-if="isBo3(m)" class="mt-2 flex flex-col gap-0.5 text-sm text-muted">
                    <li class="eyebrow text-faint">
                      Best of 3<template v-if="m.team_method"> · {{ TEAM_METHOD_LABELS[m.team_method] }} teams</template>
                    </li>
                    <li v-for="x in m.maps" :key="x.number">
                      <span class="tnum text-faint">{{ x.number }}.</span> {{ x.mode }} · <span class="text-text">{{ x.map }}</span>
                    </li>
                  </ol>
                  <p v-else class="mt-2 text-sm text-muted">
                    {{ m.mode ?? 'Mode: their call' }}<template v-if="m.map"> · {{ m.map }}</template>
                    <template v-if="m.team_method"> · {{ TEAM_METHOD_LABELS[m.team_method] }} teams</template>
                  </p>
                </template>
                <p v-if="m.status === 'drafting' && m.picking" class="mt-1 text-sm text-muted">
                  Team {{ m.picking.toUpperCase() }} is picking<template v-if="m.pick_ends_at">
                    · <UiCountdown :to="m.pick_ends_at" compact ended-label="now" /></template>
                </p>
                <div v-if="m.status !== 'voting'" class="mt-4 grid grid-cols-2 gap-3 text-sm">
                  <div v-for="t in (['a', 'b'] as const)" :key="t" class="border-l-2 border-line-strong bg-surface-2 p-3">
                    <p class="eyebrow mb-2 flex justify-between gap-2 text-faint">
                      <span>Team {{ t.toUpperCase() }}</span>
                      <span v-if="side(m, t).rating" class="tnum">Elo {{ side(m, t).rating }}</span>
                    </p>
                    <ul class="flex flex-col gap-1">
                      <li v-for="p in side(m, t).players" :key="p" class="truncate">
                        {{ p }}<span v-if="p === side(m, t).captain" class="text-faint"> (captain)</span>
                      </li>
                    </ul>
                  </div>
                </div>
                <div v-if="m.pool?.length" class="mt-3 text-sm">
                  <p class="eyebrow mb-2 text-faint">{{ m.status === 'voting' ? 'Players · Elo' : 'Still to pick · Elo' }}</p>
                  <ul class="flex flex-wrap gap-x-4 gap-y-1">
                    <li v-for="p in m.pool" :key="p.name">{{ p.name }} <span class="tnum text-faint">{{ p.rating }}</span></li>
                  </ul>
                </div>
              </UiCard>
            </li>
          </ul>
        </section>

        <div class="grid grid-cols-1 gap-6 lg:grid-cols-[1fr_24rem]">
          <!-- Recent -->
          <section aria-labelledby="recent8-title">
            <h2 id="recent8-title" class="eyebrow-line mb-3 text-faint">Recent results</h2>
            <UiEmptyState v-if="!state.recent.length" title="No 8s played yet" description="Results show up here as matches are reported." />
            <ul v-else class="flex flex-col gap-2">
              <li v-for="m in state.recent" :key="m.id" class="chamfer relative border border-line bg-surface p-4">
                <div class="flex flex-wrap items-center justify-between gap-2 text-sm">
                  <span class="font-heading">
                    8s #{{ m.number }} ·
                    <template v-if="isBo3(m)">Best of 3</template>
                    <template v-else>{{ m.mode ?? 'Mode: their call' }}<template v-if="m.map"> · {{ m.map }}</template></template>
                  </span>
                  <span v-if="m.resolved_at" class="text-xs text-muted">{{ formatLocalTime(m.resolved_at) }}</span>
                </div>
                <p v-if="isBo3(m)" class="mt-1 text-xs text-muted">
                  <template v-for="(x, i) in m.maps" :key="x.number">{{ i ? ' · ' : '' }}{{ x.mode }} on {{ x.map }}</template>
                </p>
                <p v-if="m.team_method" class="mt-1 text-xs text-muted">{{ TEAM_METHOD_LABELS[m.team_method] }} teams</p>
                <div class="mt-3 grid grid-cols-2 gap-3 text-sm">
                  <p v-for="t in (['a', 'b'] as const)" :key="t" :class="m.winner === t ? 'text-text' : 'text-muted'">
                    <span class="eyebrow mr-1" :class="m.winner === t ? 'text-win' : 'text-faint'">{{ m.winner === t ? 'Won' : 'Lost' }}</span>
                    {{ side(m, t).players.join(', ') }}
                    <span v-if="side(m, t).change != null" class="tnum block text-xs text-faint">
                      Elo {{ side(m, t).rating }} ({{ signed(side(m, t).change ?? 0) }})
                    </span>
                  </p>
                </div>
              </li>
            </ul>
          </section>

          <!-- Leaderboard -->
          <UiCard accent="neutral" as="section" aria-labelledby="lb8-title">
            <h2 id="lb8-title" class="eyebrow-line text-faint">Leaderboard</h2>
            <p class="mt-2 text-xs text-muted">Ranked by Elo, then win %. Sort by any column. {{ gamesText }} to be ranked.</p>
            <p v-if="!state.leaderboard.length" class="mt-3 text-sm text-muted">No confirmed matches yet.</p>
            <p v-else-if="!ranked.length" class="mt-3 text-sm text-muted">Nobody has played {{ minGames === 1 ? 'a confirmed game' : `${minGames} games` }} yet.</p>
            <table v-else class="mt-3 w-full text-sm">
              <caption class="sr-only">8s leaderboard, ranked by Elo; column headers sort the table</caption>
              <thead>
                <tr class="border-b border-line text-left">
                  <th scope="col" class="eyebrow py-2 text-faint">#</th>
                  <th v-for="col in lbColumns" :key="col.key" scope="col" :aria-sort="ariaSort(col.key)" class="eyebrow py-2 text-faint" :class="col.class">
                    <button
                      type="button"
                      class="ring-focus inline-flex items-center gap-1 tracking-[inherit] uppercase hover:text-text"
                      :class="sort.key === col.key ? 'text-text' : ''"
                      @click="toggleSort(col.key)"
                    >
                      {{ col.label }}
                      <svg viewBox="0 0 10 10" class="size-2.5" aria-hidden="true">
                        <path v-if="sort.key !== col.key || sort.dir === 'asc'" d="M5 2l3 3H2z" fill="currentColor" :opacity="sort.key === col.key ? 1 : 0.4" />
                        <path v-if="sort.key !== col.key || sort.dir === 'desc'" d="M5 8L2 5h6z" fill="currentColor" :opacity="sort.key === col.key ? 1 : 0.4" />
                      </svg>
                    </button>
                  </th>
                </tr>
              </thead>
              <tbody>
                <tr v-for="l in sortedRanked" :key="l.user_id" class="border-b border-line last:border-b-0">
                  <td class="tnum py-2 font-heading" :class="eloRank.get(l.user_id) === 1 ? 'text-text' : 'text-faint'">{{ eloRank.get(l.user_id) }}</td>
                  <td class="max-w-0 py-2">
                    <RouterLink :to="`/players/${l.user_id}`" class="link-hover block truncate">{{ l.name }}</RouterLink>
                    <EightsTierMark :tier="tierOf(l.user_id)" class="mt-0.5" />
                  </td>
                  <td class="tnum py-2 text-right font-semibold text-text">{{ l.rating }}</td>
                  <td class="tnum py-2 pl-2 text-right">{{ l.win_pct }}%</td>
                  <td class="tnum py-2 pl-2 text-right text-muted">{{ l.wins }}–{{ l.losses }}</td>
                </tr>
              </tbody>
            </table>
            <details v-if="unranked.length" class="mt-4 text-sm">
              <summary class="ring-focus cursor-pointer text-muted">Not ranked yet ({{ unranked.length }})</summary>
              <ul class="mt-2 flex flex-col gap-1">
                <li v-for="l in unranked" :key="l.user_id" class="flex justify-between gap-2">
                  <span class="flex min-w-0 items-center gap-2">
                    <EightsTierMark :tier="tierOf(l.user_id)" bare />
                    <RouterLink :to="`/players/${l.user_id}`" class="link-hover min-w-0 truncate">{{ l.name }}</RouterLink>
                  </span>
                  <span class="tnum shrink-0 text-faint">{{ l.wins }}–{{ l.losses }} · {{ l.rating }}</span>
                </li>
              </ul>
            </details>
          </UiCard>
        </div>

        <EightsTiersPanel :counts="tiers.counts" :placing="tiers.placing" />
      </template>
    </div>
  </div>
</template>
