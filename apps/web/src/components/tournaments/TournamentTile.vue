<script setup lang="ts">
import { computed } from 'vue'
import type { RouteLocationRaw } from 'vue-router'
import LeagueTime from '@/components/match/LeagueTime.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import { formatLines, PHASE_LABELS, phaseOf, rankText, sizeText, type TournamentSummary } from '@/lib/tournaments'

/** One tournament in a list (public page and Control center). */
const props = defineProps<{ tournament: TournamentSummary; to: RouteLocationRaw }>()
const format = computed(() => {
  const lines = formatLines(props.tournament)
  return lines.length > 1 ? `${lines[0]!.label}: ${lines[0]!.text}` : lines[0]!.text
})
const phase = computed(() => phaseOf(props.tournament))
</script>

<template>
  <RouterLink
    :to="to"
    class="chamfer texture-crack ring-focus relative flex h-full flex-col gap-3 border border-line bg-surface p-4 hover:border-muted hover:[--chamfer-line:var(--color-muted)]"
  >
    <span class="flex items-center justify-between gap-3 pr-3">
      <UiBadge :variant="phase === 'open' ? 'win' : phase === 'live' ? 'accent' : 'neutral'">{{ PHASE_LABELS[phase] }}</UiBadge>
      <span class="text-xs text-muted"><span class="tnum text-text">{{ tournament.ready_teams }}/{{ tournament.max_teams }}</span> teams</span>
    </span>
    <span class="font-heading text-2xl leading-none break-words">{{ tournament.name }}</span>
    <span class="text-sm text-muted">{{ sizeText(tournament) }} · {{ rankText(tournament) }}<br />{{ format }}</span>
    <span class="text-sm break-words">
      <span class="text-muted">Entry</span> {{ tournament.entry_fee ?? 'Free' }}
      <template v-if="tournament.prize_pool"> · <span class="text-muted">Prize pool</span> {{ tournament.prize_pool }}</template>
    </span>
    <span class="mt-auto text-sm">
      <template v-if="tournament.winner">Won by <span class="font-semibold">{{ tournament.winner.name }}</span></template>
      <template v-else><LeagueTime :iso="tournament.starts_at" /></template>
    </span>
  </RouterLink>
</template>
