<script setup lang="ts">
import { computed } from 'vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import OpponentReplays from './OpponentReplays.vue'
import ScoutReport from './ScoutReport.vue'
import { useReady } from '@/composables/useReady'
import { useVodReview } from '@/composables/useVodReview'
import { slotName } from '@/lib/bracket'
import { weekLabel } from '@/lib/preseason'
import type { MatchCardData } from '@/composables/useMatches'

/** My Team → VOD review: this week's opponents, each with their replays and a scouting report. */
const props = defineProps<{ teamId: string }>()
const { opponents, loading, failed, reload } = useVodReview(() => props.teamId)
const ready = useReady(() => loading.value)

const label = (m: MatchCardData) => (m.stage === 'playoff' ? (slotName(m.bracketSlot) ?? 'Playoffs') : weekLabel(m.week))
const single = computed(() => opponents.value.length === 1)
</script>

<template>
  <UiLoader v-if="!ready" size="panel" label="Loading replays…" />
  <UiEmptyState v-else-if="failed" title="Couldn't load the replays" description="Check your connection and try again.">
    <UiButton variant="secondary" @click="reload()">Try again</UiButton>
  </UiEmptyState>
  <UiEmptyState
    v-else-if="!opponents.length"
    title="No matchups right now"
    description="When your team has a match to play, your opponent's replays show up here."
  />
  <div v-else class="flex flex-col gap-8">
    <p class="text-sm text-muted">
      Replays and numbers on the {{ single ? 'team' : 'teams' }} you play next, from this season. This page changes with your matchups.
    </p>
    <section v-for="o in opponents" :key="o.match.id" :aria-labelledby="`vod-${o.match.id}`">
      <div class="mb-4 flex flex-wrap items-center gap-x-4 gap-y-3 border-b border-line pb-4">
        <TeamLogo :tag="o.opponent.tag" :name="o.opponent.name" :logo-url="o.opponent.logoUrl" size="md" decorative />
        <div class="min-w-0 flex-1">
          <p class="eyebrow text-muted">{{ label(o.match) }}</p>
          <h2 :id="`vod-${o.match.id}`" class="truncate font-heading text-2xl leading-tight">
            <span class="text-muted">vs</span> <RouterLink :to="`/teams/${o.opponent.id}`" class="link-hover">{{ o.opponent.name }}</RouterLink>
          </h2>
          <p class="text-sm text-muted">
            <template v-if="o.match.timeTbd">Time not set yet · must start by </template><LeagueTime :iso="o.match.scheduledAt" />
          </p>
        </div>
        <UiButton :to="`/matches/${o.match.id}`" variant="secondary" size="sm">Match page</UiButton>
      </div>
      <h3 class="eyebrow-line mb-3 text-muted">Replays</h3>
      <OpponentReplays :team-name="o.opponent.name" :replays="o.replays" />
      <h3 class="eyebrow-line mt-6 mb-3 text-muted">Scouting report</h3>
      <ScoutReport :scout="o.scout" :opponent="o.opponent" />
    </section>
  </div>
</template>
