<script setup lang="ts">
import { weekLabel } from '@/lib/preseason'
import { slotName } from '@/lib/bracket'
import { computed } from 'vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import LeagueTime from './LeagueTime.vue'
import MatchStatus from './MatchStatus.vue'
import { forfeitScore } from '@/lib/reporting'
import { isVideoLink } from '@/lib/broadcast'
import { teamOutcome } from '@/lib/matchOutcome'
import type { MatchCardData } from '@/composables/useMatches'

const props = withDefaults(
  defineProps<{
    match: MatchCardData
    compact?: boolean
    /** 'card' (default) or a one-line 'row', like a ticker item. */
    layout?: 'card' | 'row'
    /** The team the list is filtered to: settled matches show Win / Loss for it. */
    forTeam?: string | null
  }>(),
  { layout: 'card' },
)

const final = computed(() => props.match.status === 'confirmed' || props.match.status === 'forfeit')
const score = (side: 'home' | 'away') => {
  const m = props.match
  if (m.status === 'forfeit') return forfeitScore(m, m[side].id)
  return side === 'home' ? m.homeSeries : m.awaySeries
}
const won = (side: 'home' | 'away') => final.value && props.match.winnerTeamId === props.match[side].id
const outcome = computed(() => teamOutcome(props.match, props.forTeam))
const label = computed(() => {
  const m = props.match
  const s = final.value ? `, final ${score('home')} to ${score('away')}` : ''
  const o = outcome.value ? `, ${outcome.value.label.toLowerCase()}` : ''
  return `${m.home.name} versus ${m.away.name}${s}${o}`
})
</script>

<template>
  <!-- Row: week · home · score/time · away · status -->
  <article
    v-if="layout === 'row'"
    class="chamfer chamfer-sm relative flex items-center gap-2 border bg-surface px-3 py-2.5 transition-colors hover:bg-surface-2"
    :class="match.broadcastLive ? 'texture-crack border-accent-dim [--chamfer-line:var(--color-accent-dim)]' : 'border-line hover:border-line-strong hover:[--chamfer-line:var(--color-line-strong)]'"
    :aria-label="label"
  >
    <span class="w-9 shrink-0 font-heading text-xs text-faint">{{ match.stage === 'playoff' ? 'PO' : weekLabel(match.week, true) }}</span>
    <span class="flex min-w-0 flex-1 items-center justify-end gap-2">
      <span class="truncate font-heading" :class="final && !won('home') ? 'text-muted' : ''">{{ match.home.tag }}</span>
      <TeamLogo :tag="match.home.tag" :logo-url="match.home.logoUrl" size="sm" decorative />
    </span>
    <span class="tnum w-20 shrink-0 text-center font-heading" aria-hidden="true">
      <template v-if="final">
        <span :class="won('home') ? 'text-text' : 'text-faint'">{{ score('home') }}</span>
        <span class="text-faint">–</span>
        <span :class="won('away') ? 'text-text' : 'text-faint'">{{ score('away') }}</span>
      </template>
      <span v-else-if="match.timeTbd" class="text-xs text-muted">Time TBD</span>
      <span v-else class="text-xs text-muted"><LeagueTime :iso="match.scheduledAt" short /></span>
    </span>
    <span class="flex min-w-0 flex-1 items-center gap-2">
      <TeamLogo :tag="match.away.tag" :logo-url="match.away.logoUrl" size="sm" decorative />
      <span class="truncate font-heading" :class="final && !won('away') ? 'text-muted' : ''">{{ match.away.tag }}</span>
    </span>
    <span
      v-if="outcome"
      class="w-5 shrink-0 text-center font-heading text-sm"
      :class="outcome.won ? 'text-win' : 'text-loss'"
      :title="outcome.label"
      aria-hidden="true"
    >{{ outcome.won ? 'W' : 'L' }}</span>
    <span v-if="match.broadcastLive" class="shrink-0 bg-live px-1.5 py-0.5 font-heading text-[10px] tracking-wider text-on-accent">LIVE</span>
    <RouterLink :to="`/matches/${match.id}`" class="ring-focus absolute inset-0">
      <span class="sr-only">{{ label }}</span>
    </RouterLink>
  </article>

  <article
    v-else
    class="chamfer relative flex flex-col gap-3 border bg-surface p-4 shadow-panel transition-[border-color,background-color,transform] duration-150 hover:-translate-y-px hover:bg-surface-2 motion-reduce:hover:translate-y-0"
    :class="match.broadcastLive ? 'texture-crack card-accent border-accent-dim [--chamfer-line:var(--color-accent)]' : 'border-line hover:border-line-strong hover:[--chamfer-line:var(--color-line-strong)]'"
    :aria-label="label"
  >
    <div class="flex items-center justify-between gap-2 text-xs text-muted">
      <span>
        <template v-if="match.stage === 'playoff'">{{ slotName(match.bracketSlot) ?? `Playoffs · ${weekLabel(match.week)}` }}</template>
        <template v-else>{{ weekLabel(match.week) }}</template>
        <!-- A scheduled match's time (or "Time TBD") is in the status tag; here only the deadline or a past match's time. -->
        <template v-if="match.timeTbd"> · by <LeagueTime :iso="match.scheduledAt" /></template>
        <template v-else-if="match.status !== 'scheduled' || outcome"> · <LeagueTime :iso="match.scheduledAt" /></template>
      </span>
      <MatchStatus :match="match" :for-team="forTeam" />
    </div>

    <div class="flex flex-col gap-2">
      <div v-for="side in ['home', 'away'] as const" :key="side" class="flex items-center gap-3">
        <TeamLogo :tag="match[side].tag" :name="match[side].name" :logo-url="match[side].logoUrl" size="sm" decorative />
        <span class="min-w-0 flex-1 truncate" :class="final && !won(side) ? 'text-muted' : 'font-medium'">{{ match[side].name }}</span>
        <span
          v-if="final"
          class="tnum w-6 text-right font-heading text-xl"
          :class="won(side) ? 'text-text' : 'text-faint'"
          aria-hidden="true"
        >{{ score(side) }}</span>
      </div>
    </div>

    <div v-if="!compact || match.broadcastLive" class="flex items-center justify-between gap-2">
      <RouterLink :to="`/matches/${match.id}`" class="text-sm font-semibold text-text after:absolute after:inset-0 link-hover focus-visible:outline-none focus-visible:after:shadow-[inset_0_0_0_2px_var(--color-accent)]">
        {{ final ? 'Match details' : 'Preview' }}<span class="sr-only">: {{ match.home.name }} vs {{ match.away.name }}</span>
      </RouterLink>
      <RouterLink
        v-if="match.broadcastLive && match.broadcastUrl"
        :to="{ path: '/watch', query: { match: match.id } }"
        class="chamfer chamfer-sm ring-focus relative z-10 bg-accent px-3 py-1 font-heading text-xs tracking-wider text-on-accent [--chamfer-line:var(--color-accent)] hover:bg-accent-strong"
      >
        <span aria-hidden="true">●</span> LIVE · Watch<span class="sr-only"> {{ match.home.name }} vs {{ match.away.name }} live</span>
      </RouterLink>
      <RouterLink
        v-else-if="match.vodUrl && !compact"
        :to="{ path: `/matches/${match.id}`, hash: '#replay' }"
        class="relative z-10 text-xs text-muted link-hover"
      >
        Watch replay<span class="sr-only"> of {{ match.home.name }} vs {{ match.away.name }}</span>
      </RouterLink>
      <!-- No replay saved, but the stream link was itself a video (YouTube live). A bare channel link isn't a replay. -->
      <a
        v-else-if="!match.broadcastLive && isVideoLink(match.broadcastUrl) && !compact"
        :href="match.broadcastUrl!"
        target="_blank"
        rel="noopener noreferrer"
        class="relative z-10 text-xs text-muted link-hover"
      >
        Watch replay<span class="sr-only"> of {{ match.home.name }} vs {{ match.away.name }} (opens in a new tab)</span>
      </a>
    </div>
    <!-- Compact cards have no footer link: the whole card links to the match. -->
    <RouterLink v-else :to="`/matches/${match.id}`" class="ring-focus absolute inset-0">
      <span class="sr-only">{{ label }}</span>
    </RouterLink>
  </article>
</template>
