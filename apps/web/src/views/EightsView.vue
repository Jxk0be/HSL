<script setup lang="ts">
import { computed, ref } from 'vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import UiPodium from '@/components/ui/UiPodium.vue'
import DiscordGlyph from '@/components/brand/DiscordGlyph.vue'
import EightsLobby from '@/components/eights/EightsLobby.vue'
import EightsMatchCard from '@/components/eights/EightsMatchCard.vue'
import EightsTable from '@/components/eights/EightsTable.vue'
import EightsTierMark from '@/components/eights/EightsTierMark.vue'
import EightsTiersPanel from '@/components/eights/EightsTiersPanel.vue'
import PodiumCard from '@/components/stats/PodiumCard.vue'
import { useEights, useEightsArt, useEightsQueueAdmin, type QueuedPlayer } from '@/composables/useEights'
import { useReady } from '@/composables/useReady'
import { useToast } from '@/composables/useToast'
import { assignTiers } from '@/lib/eightsTiers'
import { shortGamertag } from '@/lib/players'
import { useAuthStore } from '@/stores/auth'
import { site } from '@/config/site'

const { state, loading, error, reload } = useEights()
const { face, mapImages, loading: artLoading } = useEightsArt()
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
// Latched: later reloads (after an action, polling) keep the content instead of re-showing the loader.
const ready = useReady(() => loading.value || artLoading.value)

const leaders = computed(() => state.value?.leaderboard ?? [])
const ranked = computed(() => leaders.value.filter((l) => l.ranked))
const unranked = computed(() => leaders.value.filter((l) => !l.ranked))
const podium = computed(() => ranked.value.slice(0, 3).map((row) => ({ key: row.user_id, row, face: face(row.name) })))
const tiers = computed(() => assignTiers(leaders.value))
const tierOf = (userId: string) => tiers.value.tiers.get(userId) ?? null
const me = computed(() => auth.user?.id ?? null)

const FIRST_RESULTS = 4
const allResults = ref(false)
const results = computed(() => (state.value?.recent ?? []).slice(0, allResults.value ? undefined : FIRST_RESULTS))

const bo3Order = computed(() => (state.value?.bo3_modes.length ? state.value.bo3_modes.join(' → ') : 'Hardpoint → S&D → Hijack'))
const steps = computed(() => [
  { title: 'Queue up', text: 'Join from the 8s channel in Discord. You need a linked account with an Activision ID, not a team. Your spot lasts 2 hours.' },
  { title: 'Vote', text: `At 8 players the lobby votes. Best of 1: you pick the mode and the map is random. Best of 3: ${bo3Order.value}, with a random map for each.` },
  { title: 'Make teams', text: 'Also by vote: Balanced by Elo, Random, or two Captains who draft.' },
  { title: 'Play for Elo', text: 'Beat a stronger team and you gain more; lose to a weaker one and you drop more. Your first 10 games move your Elo faster.' },
])
</script>

<template>
  <div>
    <PageHeader art="eights" eyebrow="8s" title="Pick-up 4v4s" description="Casual 4v4s in Discord, any night. Fill the queue, vote, play for Elo.">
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

    <div class="mx-auto flex max-w-7xl flex-col gap-8 px-4 py-5 sm:px-6">
      <UiLoader v-if="!ready" />
      <p v-else-if="!state" role="alert" class="text-loss">{{ error }}</p>
      <template v-else>
        <EightsLobby :count="state.queue_count" :names="state.queue" :face="face" :players="queuePlayers" :busy="queueBusy" @remove="onRemoveQueued" @clear="onClearQueue" />

        <section v-if="state.live.length" aria-labelledby="live8-title">
          <h2 id="live8-title" class="mb-3 font-heading text-2xl sm:text-3xl">Happening now</h2>
          <ul class="grid grid-cols-1 gap-3 md:grid-cols-2">
            <li v-for="m in state.live" :key="m.id" class="min-w-0"><EightsMatchCard :match="m" :face="face" :map-images="mapImages" :bo3-order="bo3Order" /></li>
          </ul>
        </section>

        <div class="grid grid-cols-1 items-start gap-8 lg:grid-cols-[minmax(0,1fr)_24rem] lg:gap-6">
          <section aria-labelledby="lb8-title" class="min-w-0">
            <h2 id="lb8-title" class="mb-3 font-heading text-2xl sm:text-3xl">Leaderboard</h2>
            <UiEmptyState v-if="!ranked.length" title="No one is ranked yet" description="Players show up here after their first confirmed match." />
            <template v-else>
              <UiPodium :entries="podium" label="Top 3 by Elo" class="mb-3">
                <template #default="{ entry, rank }">
                  <PodiumCard
                    :name="entry.row.name"
                    :to="`/players/${entry.row.user_id}`"
                    :card="entry.face?.callingCard"
                    :avatar-url="entry.face?.avatarUrl"
                    :rank="rank"
                    label="Elo"
                    :value="String(entry.row.rating)"
                  >
                    <EightsTierMark :tier="tierOf(entry.row.user_id)" class="mt-1" />
                    <template #note>{{ entry.row.wins }}–{{ entry.row.losses }} · {{ entry.row.win_pct }}%</template>
                  </PodiumCard>
                </template>
              </UiPodium>
              <EightsTable :rows="ranked" :face="face" :tier="tierOf" :me="me" />
            </template>
            <details v-if="unranked.length" class="chamfer relative mt-3 border border-line bg-surface p-4 text-sm">
              <summary class="ring-focus cursor-pointer font-heading text-lg">Not ranked yet ({{ unranked.length }})</summary>
              <ul class="mt-3 flex flex-col gap-2">
                <li v-for="l in unranked" :key="l.user_id" class="flex justify-between gap-2">
                  <RouterLink :to="`/players/${l.user_id}`" class="link-hover min-w-0 truncate">{{ shortGamertag(l.name) }}</RouterLink>
                  <span class="tnum shrink-0 text-muted">{{ l.wins }}–{{ l.losses }} · {{ l.rating }}</span>
                </li>
              </ul>
            </details>
          </section>

          <section aria-labelledby="recent8-title" class="min-w-0">
            <h2 id="recent8-title" class="mb-3 font-heading text-2xl sm:text-3xl">Latest results</h2>
            <UiEmptyState v-if="!state.recent.length" title="No 8s played yet" description="Results show up here as matches are reported." />
            <template v-else>
              <ul class="grid grid-cols-1 gap-3 md:grid-cols-2 lg:grid-cols-1">
                <li v-for="m in results" :key="m.id" class="min-w-0"><EightsMatchCard :match="m" :face="face" :map-images="mapImages" /></li>
              </ul>
              <UiButton v-if="state.recent.length > FIRST_RESULTS" variant="secondary" block class="mt-3" :aria-expanded="allResults" @click="allResults = !allResults">
                {{ allResults ? 'Show fewer' : `Show the last ${state.recent.length}` }}
              </UiButton>
            </template>
          </section>
        </div>

        <EightsTiersPanel :counts="tiers.counts" :mine="me ? tierOf(me) : null" />

        <section aria-labelledby="how8-title">
          <h2 id="how8-title" class="mb-3 font-heading text-2xl sm:text-3xl">How 8s work</h2>
          <ol class="chamfer relative grid grid-cols-1 gap-px border border-line bg-line sm:grid-cols-2 lg:grid-cols-4">
            <li v-for="(s, i) in steps" :key="s.title" class="bg-surface p-4">
              <h3 class="font-heading text-xl"><span class="mr-2 text-muted" aria-hidden="true">{{ i + 1 }}</span>{{ s.title }}</h3>
              <p class="mt-1 text-sm text-muted">{{ s.text }}</p>
            </li>
          </ol>
          <p class="mt-3 text-sm text-muted">8s are separate from the league. League eligibility uses your Call of Duty rank (<RouterLink to="/rules#2.8" class="link">rules 2.8–2.10</RouterLink>).</p>
        </section>
      </template>
    </div>
  </div>
</template>
