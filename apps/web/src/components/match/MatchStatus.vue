<script setup lang="ts">
import UiBadge from '@/components/ui/UiBadge.vue'
import { computed } from 'vue'
import type { MatchCardData } from '@/composables/useMatches'
import { teamOutcome } from '@/lib/matchOutcome'
import { formatLeagueTime, formatLocalTime } from '@/lib/time'

/** `forTeam`: when the list is filtered to one team, a settled match shows Win / Loss for that team instead of Final. */
const props = defineProps<{ match: MatchCardData; forTeam?: string | null }>()
const outcome = computed(() => teamOutcome(props.match, props.forTeam))

/**
 * A scheduled match shows its time instead of "Scheduled": the agreed time in the viewer's zone
 * (Eastern on hover), or "Time TBD" while the teams haven't picked one.
 */
const scheduled = computed(() => props.match.status === 'scheduled' && !outcome.value)

const labels: Record<MatchCardData['status'], string> = {
  scheduled: 'Scheduled',
  checkin_open: 'Check-in open',
  live: 'In progress',
  awaiting_reports: 'Awaiting reports',
  disputed: 'Disputed',
  confirmed: 'Final',
  forfeit: 'Forfeit',
  cancelled: 'Canceled',
}
</script>

<template>
  <span class="inline-flex flex-wrap items-center gap-1.5">
    <UiBadge v-if="match.broadcastLive" variant="live">Live</UiBadge>
    <UiBadge v-if="outcome" :variant="outcome.won ? 'win' : 'loss'">{{ outcome.label }}</UiBadge>
    <template v-else-if="scheduled">
      <UiBadge v-if="match.timeTbd" variant="outline">Time TBD</UiBadge>
      <UiBadge v-else variant="neutral" :title="formatLeagueTime(match.scheduledAt)">
        <time :datetime="match.scheduledAt" class="tnum">{{ formatLocalTime(match.scheduledAt) }}</time>
      </UiBadge>
    </template>
    <UiBadge
      v-else
      :variant="
        match.status === 'confirmed' ? 'win'
        : match.status === 'disputed' || match.status === 'forfeit' || match.status === 'cancelled' ? 'loss'
        : match.status === 'checkin_open' || match.status === 'live' ? 'accent'
        : 'neutral'
      "
    >
      {{ match.status === 'forfeit' && match.doubleForfeit ? 'Double forfeit' : labels[match.status] }}
    </UiBadge>
    <UiBadge v-if="match.counted === false" variant="outline" title="Kept as history. It doesn't count in standings or stats.">Not counted</UiBadge>
    <UiBadge v-if="!match.playBy && match.scheduledAt !== match.defaultAt && match.status !== 'confirmed'" variant="outline">Rescheduled</UiBadge>
  </span>
</template>
