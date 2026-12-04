<script setup lang="ts">
import { computed } from 'vue'
import { useRecentResults } from '@/composables/useRecentResults'
import { weekLabel } from '@/lib/preseason'
import type { MatchCardData } from '@/composables/useMatches'
import { seriesScore } from '@/lib/reporting'

const { results } = useRecentResults()

/** About 4 seconds per item, so the speed stays the same however many results there are. */
const duration = computed(() => `${Math.max(results.value.length, 4) * 4}s`)

function label(m: MatchCardData): string {
  if (m.stage === 'playoff') return 'PO'
  return weekLabel(m.week, true).replace('Wk ', 'W')
}
function homeWon(m: MatchCardData) {
  return m.winnerTeamId === m.home.id
}
function awayWon(m: MatchCardData) {
  return m.winnerTeamId === m.away.id
}
function srText(m: MatchCardData) {
  const ff = m.status === 'forfeit' ? (m.doubleForfeit ? ' (double forfeit)' : ' (forfeit)') : ''
  return `${weekLabel(m.week)}: ${m.home.name} ${seriesScore(m, 'home')}, ${m.away.name} ${seriesScore(m, 'away')}${ff}`
}
</script>

<template>
  <div
    v-if="results.length"
    class="ticker-mask group relative flex h-full min-w-0 flex-1 items-center overflow-hidden"
    role="region"
    aria-label="Recent results"
  >
    <div class="ticker-track flex w-max items-center" :style="{ '--ticker-duration': duration }">
      <ul v-for="copy in 2" :key="copy" class="flex shrink-0 items-center" :aria-hidden="copy === 2 ? 'true' : undefined">
        <li v-for="m in results" :key="m.id">
          <RouterLink
            :to="`/matches/${m.id}`"
            class="flex items-center gap-2 border-r border-line px-3.5 py-1 text-xs whitespace-nowrap text-faint hover:bg-surface-2 hover:text-text focus-visible:outline-offset-[-2px]"
            :tabindex="copy === 2 ? -1 : undefined"
          >
            <span class="contents" aria-hidden="true">
              <span class="eyebrow text-[0.625rem] text-faint">{{ label(m) }}</span>
              <span class="font-semibold" :class="homeWon(m) ? 'text-text' : 'text-muted'">{{ m.home.tag }}</span>
              <span class="tnum">
                <span :class="homeWon(m) ? 'text-text' : 'text-faint'">{{ seriesScore(m, 'home') }}</span><span class="text-faint">–</span><span
                  :class="awayWon(m) ? 'text-text' : 'text-faint'"
                  >{{ seriesScore(m, 'away') }}</span
                >
              </span>
              <span class="font-semibold" :class="awayWon(m) ? 'text-text' : 'text-muted'">{{ m.away.tag }}</span>
              <span v-if="m.status === 'forfeit'" class="eyebrow text-[0.625rem] text-loss">FF</span>
            </span>
            <span class="sr-only">{{ srText(m) }}</span>
          </RouterLink>
        </li>
      </ul>
    </div>
  </div>
  <div v-else class="flex-1" />
</template>

<style scoped>
.ticker-track {
  animation: ticker var(--ticker-duration) linear infinite;
}
.group:hover .ticker-track,
.group:focus-within .ticker-track {
  animation-play-state: paused;
}
.ticker-mask {
  mask-image: linear-gradient(to right, transparent, #000 32px, #000 calc(100% - 32px), transparent);
}
@keyframes ticker {
  to {
    transform: translateX(-50%);
  }
}
@media (prefers-reduced-motion: reduce) {
  .ticker-track {
    animation: none;
  }
  .ticker-mask {
    overflow-x: auto;
  }
}
</style>
