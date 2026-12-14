<script setup lang="ts">
import UiLoader from '@/components/ui/UiLoader.vue'
import OpponentReplays from '@/components/team/OpponentReplays.vue'
import ScoutReport from '@/components/team/ScoutReport.vue'
import { useReady } from '@/composables/useReady'
import { useOpponentReview } from '@/composables/useVodReview'
import type { MatchTeam } from '@/composables/useMatches'

/** Match page, before the match: the viewer's opponent's replays and scouting report. */
const props = defineProps<{ teamId: string; opponent: MatchTeam }>()
const { review, loading, failed } = useOpponentReview(() => props.teamId, () => props.opponent.id)
const ready = useReady(() => loading.value)
</script>

<template>
  <section id="vod-review" aria-labelledby="vod-review-title" class="scroll-mt-24">
    <h2 id="vod-review-title" class="eyebrow-line mb-3 text-muted">VOD review · {{ opponent.name }}</h2>
    <UiLoader v-if="!ready" size="panel" label="Loading replays…" />
    <p v-else-if="failed || !review" class="text-sm text-muted">Couldn't load the replays. Refresh the page to try again.</p>
    <template v-else>
      <OpponentReplays :team-name="opponent.name" :replays="review.replays" />
      <h3 class="eyebrow-line mt-6 mb-3 text-muted">Scouting report · {{ opponent.name }}</h3>
      <ScoutReport :scout="review.scout" :opponent="opponent" />
    </template>
  </section>
</template>
