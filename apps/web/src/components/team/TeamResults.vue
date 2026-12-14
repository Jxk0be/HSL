<script setup lang="ts">
import { computed } from 'vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import type { MatchCardData } from '@/composables/useMatches'
import { slotName } from '@/lib/bracket'
import { teamOutcome } from '@/lib/matchOutcome'
import { weekLabel } from '@/lib/preseason'
import { seriesScore } from '@/lib/reporting'

/** Settled matches from one team's side, one line each. */
const props = defineProps<{ matches: MatchCardData[]; teamId: string }>()
const rows = computed(() =>
  props.matches.map((m) => {
    const [us, them] = m.home.id === props.teamId ? (['home', 'away'] as const) : (['away', 'home'] as const)
    return {
      id: m.id,
      opponent: m[them],
      when: slotName(m.bracketSlot) ?? weekLabel(m.week),
      counted: m.counted,
      score: `${seriesScore(m, us)}–${seriesScore(m, them)}`,
      outcome: teamOutcome(m, props.teamId),
    }
  }),
)
</script>

<template>
  <ol class="flex flex-col">
    <li v-for="r in rows" :key="r.id" class="border-b border-line last:border-b-0">
      <RouterLink :to="`/matches/${r.id}`" class="ring-focus flex min-h-14 items-center gap-3 px-4 py-2 text-sm hover:bg-surface-2">
        <span class="h-8 w-1 shrink-0" :class="r.outcome?.won ? 'bg-win' : 'bg-loss/60'" aria-hidden="true" />
        <TeamLogo :tag="r.opponent.tag" :name="r.opponent.name" :logo-url="r.opponent.logoUrl" size="sm" decorative />
        <span class="min-w-0 flex-1">
          <span class="block truncate font-semibold"><span class="font-normal text-muted">vs</span> {{ r.opponent.name }}</span>
          <span class="block truncate text-xs text-muted">{{ r.when }}<span v-if="!r.counted" title="Kept as history. It doesn't count in standings or stats."> · Not counted</span></span>
        </span>
        <span class="shrink-0 text-right">
          <span class="tnum block text-base font-bold">{{ r.score }}</span>
          <span class="block text-xs" :class="r.outcome?.won ? 'text-win' : 'text-loss'">{{ r.outcome?.label }}</span>
        </span>
      </RouterLink>
    </li>
  </ol>
</template>
