<script setup lang="ts">
import { computed } from 'vue'
import { Check, X } from 'lucide-vue-next'
import LeagueTime from '@/components/match/LeagueTime.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import type { MatchCardData } from '@/composables/useMatches'
import type { PickemCrowd } from '@/composables/usePickem'
import { crowdShare, isMatchOpen, matchVerdict, type Picks } from '@/lib/pickem'

/** One week's matches: tap the winner of each. Every pick saves by itself and closes when its match starts. */
const props = defineProps<{ matches: MatchCardData[]; picks: Picks; crowd: PickemCrowd[]; now: number }>()
const emit = defineEmits<{ pick: [matchId: string, teamId: string] }>()

const rows = computed(() =>
  props.matches.map((m) => ({
    m,
    open: isMatchOpen(m, props.now),
    verdict: matchVerdict(m, props.picks[m.id]),
    teams: [m.home, m.away].map((t) => ({ ...t, picked: props.picks[m.id] === t.id, share: crowdShare(props.crowd, m.id, t.id) })),
  })),
)
const closedLabel = (m: MatchCardData) => (m.status === 'cancelled' ? 'Canceled' : m.winnerTeamId ? 'Final' : 'Picks closed')
</script>

<template>
  <ul class="grid grid-cols-1 gap-3 sm:grid-cols-2">
    <li
      v-for="{ m, open, verdict, teams } in rows"
      :key="m.id"
      role="group"
      :aria-label="`${m.home.name} vs ${m.away.name}`"
      class="chamfer chamfer-sm relative border border-line bg-surface"
    >
      <p class="flex items-center justify-between gap-2 border-b border-line py-1.5 pr-4 pl-3 text-xs text-muted">
        <span v-if="open">{{ m.timeTbd ? 'No time yet, closes by' : 'Closes' }} <LeagueTime :iso="m.scheduledAt" /></span>
        <RouterLink v-else :to="`/matches/${m.id}`" class="link-hover">{{ closedLabel(m) }}</RouterLink>
        <span v-if="verdict === 'right'" class="tnum flex items-center gap-1 font-semibold text-win">
          <Check class="size-3.5" aria-hidden="true" />+1<span class="sr-only"> point</span>
        </span>
        <span v-else-if="verdict === 'wrong'" class="flex items-center gap-1 text-loss"><X class="size-3.5" aria-hidden="true" />Missed</span>
      </p>
      <div class="grid grid-cols-2 divide-x divide-line">
        <component
          :is="open ? 'button' : 'div'"
          v-for="t in teams"
          :key="t.id"
          v-bind="open ? { type: 'button', 'aria-pressed': t.picked } : {}"
          class="flex min-h-14 min-w-0 items-center gap-2.5 px-3 py-2 text-left text-sm"
          :class="[
            t.picked ? 'bg-brand font-semibold text-on-brand' : open ? 'cursor-pointer hover:bg-surface-2' : 'text-muted',
            open ? 'ring-focus' : '',
          ]"
          @click="open && emit('pick', m.id, t.id)"
        >
          <TeamLogo :tag="t.tag" :logo-url="t.logoUrl" size="sm" decorative />
          <span class="min-w-0 flex-1 truncate">{{ t.name }}</span>
          <span v-if="!open && t.picked" class="sr-only">(your pick)</span>
          <span v-if="t.share !== null" class="tnum text-xs" title="Share of everyone's picks">{{ t.share }}%</span>
        </component>
      </div>
    </li>
  </ul>
</template>
