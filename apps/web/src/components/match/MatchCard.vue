<script setup lang="ts">
import { computed } from 'vue'
import LeagueTime from './LeagueTime.vue'
import BannedTag from '@/components/team/BannedTag.vue'
import { useTeamBans } from '@/composables/useTeamBans'
import { useVetoLineup } from '@/composables/useVeto'
import type { MatchCardData } from '@/composables/useMatches'
import { slotName } from '@/lib/bracket'
import { isVideoLink } from '@/lib/broadcast'
import { statusWord, teamOutcome } from '@/lib/matchOutcome'
import { weekLabel } from '@/lib/preseason'
import { seriesScore } from '@/lib/reporting'
import { formatLocalDate, formatLocalDay } from '@/lib/time'
import { lineupText } from '@/lib/veto'
import { useAuthStore } from '@/stores/auth'

/**
 * A match, the same everywhere on the site: both logos, each side lit by its own logo, the score or
 * VS between them. 'card' is the poster; 'row' is a one-line strip for long lists and phones.
 * The whole thing opens the match; the viewer's own matches have a bone edge, live ones a gold one.
 */
const props = withDefaults(
  defineProps<{
    match: MatchCardData
    layout?: 'card' | 'row'
    /** The team the list is filtered to: settled matches show Win / Loss for it. */
    forTeam?: string | null
    /** Playoff seeds by team id, shown before the names (cards only). */
    seeds?: ReadonlyMap<string, number>
  }>(),
  { layout: 'card', forTeam: null, seeds: undefined },
)
const auth = useAuthStore()
const bans = useTeamBans()
const lineup = useVetoLineup(() => props.match)

const SIDES = ['home', 'away'] as const
type Side = (typeof SIDES)[number]
const settled = computed(() => props.match.status === 'confirmed' || props.match.status === 'forfeit')
const off = computed(() => props.match.status === 'cancelled')
const lost = (side: Side) => settled.value && props.match.winnerTeamId !== props.match[side].id
const dim = (side: Side) => lost(side) || off.value
/** Not when the list is one team's own: every match would be marked. */
const mine = computed(() => !props.forTeam && Boolean(auth.team) && SIDES.some((s) => props.match[s].id === auth.team?.id))
const outcome = computed(() => teamOutcome(props.match, props.forTeam))
const word = computed(() => statusWord(props.match))
const rescheduled = computed(() => !props.match.playBy && props.match.scheduledAt !== props.match.defaultAt && !settled.value && !off.value)
const edge = computed(() =>
  props.match.broadcastLive ? 'border-accent [--chamfer-line:var(--color-accent)]'
  : mine.value ? 'border-text [--chamfer-line:var(--color-text)]'
  : 'border-line hover:border-muted hover:[--chamfer-line:var(--color-muted)]',
)
const label = computed(() => {
  const m = props.match
  const s = settled.value ? `, final ${seriesScore(m, 'home')} to ${seriesScore(m, 'away')}` : ''
  const n = (side: Side) => `${m[side].name}${bans.isTeamBanned(m[side].id) ? ' (banned from the league)' : ''}`
  return `${n('home')} vs ${n('away')}${s}${outcome.value ? `, ${outcome.value.label.toLowerCase()}` : ''}${mine.value ? ' (your match)' : ''}`
})
/** A saved replay, or a stream link that was itself a video. A bare channel link isn't a replay. */
const replay = computed(() => !props.match.broadcastLive && (props.match.vodUrl ? 'page' : isVideoLink(props.match.broadcastUrl) ? 'link' : null))
</script>

<template>
  <article
    class="chamfer relative isolate overflow-hidden border bg-surface"
    :class="[edge, layout === 'row' ? 'chamfer-sm' : '@container flex h-full flex-col']"
  >
    <!-- Each half glows in its team's own colors. -->
    <div class="pointer-events-none absolute inset-0 -z-10 grid grid-cols-2" aria-hidden="true">
      <div v-for="side in SIDES" :key="side" class="relative overflow-hidden" :class="dim(side) ? 'opacity-35' : ''">
        <img v-if="match[side].logoUrl" :src="match[side].logoUrl!" alt="" loading="lazy" decoding="async" class="absolute inset-0 size-full scale-150 object-cover blur-2xl saturate-200" :class="layout === 'row' ? 'opacity-70' : 'opacity-45'" />
      </div>
      <div v-if="layout === 'row'" class="absolute inset-0 bg-gradient-to-r from-surface/30 via-surface to-surface/30" />
      <div v-else class="absolute inset-0 bg-gradient-to-t from-surface from-15% via-surface/50 to-surface/20" />
    </div>

    <!-- Strip: home · score or time · away -->
    <div v-if="layout === 'row'" class="grid min-h-16 grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)] items-center gap-1 px-2 py-1.5 sm:gap-2 sm:px-3">
      <div
        v-for="side in SIDES"
        :key="side"
        class="flex min-w-0 items-center gap-2 sm:gap-3"
        :class="[side === 'home' ? 'flex-row-reverse text-right' : 'order-3', dim(side) ? 'opacity-55' : '']"
      >
        <img v-if="match[side].logoUrl" :src="match[side].logoUrl!" alt="" loading="lazy" decoding="async" class="logo-art size-10 shrink-0 object-contain mix-blend-lighten" />
        <span v-else class="grid size-10 shrink-0 place-items-center" aria-hidden="true"><span class="grid size-8 place-items-center border border-line-strong font-heading text-sm text-muted">{{ match[side].tag.slice(0, 1) }}</span></span>
        <span class="truncate font-heading text-base sm:hidden">{{ match[side].tag }}</span>
        <span class="hidden truncate font-heading text-base sm:block">{{ match[side].name }}</span>
        <BannedTag :ban="bans.teamBan(match[side].id)" size="xs" aria-hidden="true" />
      </div>
      <div class="order-2 min-w-26 text-center leading-tight whitespace-nowrap">
        <p v-if="settled" class="tnum text-xl font-bold" aria-hidden="true">
          <span :class="lost('home') ? 'text-muted' : ''">{{ seriesScore(match, 'home') }}</span><span class="text-muted">–</span><span :class="lost('away') ? 'text-muted' : ''">{{ seriesScore(match, 'away') }}</span>
        </p>
        <p v-else-if="match.broadcastLive" class="font-heading text-base text-accent">Live now</p>
        <p v-else-if="off" class="text-sm font-semibold text-muted">Canceled</p>
        <p v-else class="text-sm font-semibold"><template v-if="match.timeTbd">Time TBD</template><LeagueTime v-else :iso="match.scheduledAt" short /></p>
        <p class="mt-0.5 text-[0.6875rem] text-muted">
          <template v-if="settled">
            <span v-if="outcome" class="font-semibold" :class="outcome.won ? 'text-win' : 'text-loss'">{{ outcome.won ? 'Win' : 'Loss' }}<template v-if="match.status === 'forfeit'"> · FF</template></span>
            <template v-else>{{ match.status === 'forfeit' ? (match.doubleForfeit ? 'Double FF' : 'Forfeit') : 'Final' }}</template>
            · {{ formatLocalDate(match.scheduledAt) }}
          </template>
          <template v-else-if="word && !off">{{ word }}</template>
          <template v-else><template v-if="match.timeTbd">by </template>{{ formatLocalDay(match.scheduledAt) }}</template>
        </p>
        <p v-if="match.counted === false" class="text-[0.6875rem] text-muted" title="Kept as history. It doesn't count in standings or stats.">Not counted</p>
      </div>
      <RouterLink :to="`/matches/${match.id}`" class="ring-focus absolute inset-0 z-[1]"><span class="sr-only">{{ label }}</span></RouterLink>
    </div>

    <!-- Poster -->
    <template v-else>
      <div class="flex items-center justify-between gap-3 pt-3 pr-6 pl-4 text-xs text-muted">
        <span class="font-semibold whitespace-nowrap text-text">{{ slotName(match.bracketSlot) ?? (match.stage === 'playoff' ? 'Playoffs' : weekLabel(match.week)) }}</span>
        <span class="truncate">
          <span v-if="outcome" class="font-semibold" :class="outcome.won ? 'text-win' : 'text-loss'">{{ outcome.label }}</span>
          <span v-else-if="match.counted === false" title="Kept as history. It doesn't count in standings or stats.">Not counted</span>
          <template v-else-if="rescheduled">Rescheduled</template>
          <span v-else-if="mine" class="font-semibold text-text">Your match</span>
          <template v-else>Best of {{ match.bestOf }}</template>
        </span>
      </div>

      <div class="grid flex-1 grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)] items-center gap-1.5 px-2 py-1 @xs:gap-2 @xs:px-3 sm:py-3">
        <div
          v-for="side in SIDES"
          :key="side"
          class="flex min-w-0 flex-col items-center gap-1 text-center sm:gap-2"
          :class="[side === 'away' ? 'order-3' : '', dim(side) ? 'opacity-55' : '']"
        >
          <img v-if="match[side].logoUrl" :src="match[side].logoUrl!" alt="" loading="lazy" decoding="async" class="logo-art size-14 object-contain mix-blend-lighten sm:size-20" />
          <span v-else class="grid h-14 place-items-center font-heading text-3xl text-muted sm:h-20" aria-hidden="true">{{ match[side].tag }}</span>
          <p class="flex min-h-[2lh] items-center font-heading text-base leading-tight text-balance @xs:text-lg">
            <span class="line-clamp-2"><span v-if="seeds?.has(match[side].id)" class="tnum mr-1.5 text-xs text-muted"><span class="sr-only">Seed </span>{{ seeds.get(match[side].id) }}</span>{{ match[side].name }}</span>
          </p>
          <BannedTag :ban="bans.teamBan(match[side].id)" size="xs" aria-hidden="true" />
        </div>
        <p v-if="settled" class="tnum order-2 text-2xl font-bold @xs:text-3xl" aria-hidden="true">
          <span :class="lost('home') ? 'text-muted' : ''">{{ seriesScore(match, 'home') }}</span><span class="text-muted">–</span><span :class="lost('away') ? 'text-muted' : ''">{{ seriesScore(match, 'away') }}</span>
        </p>
        <p v-else class="order-2 font-heading text-2xl text-muted" aria-hidden="true">VS</p>
      </div>

      <p v-if="lineup" class="px-4 pb-2 text-center text-xs text-muted">{{ lineupText(lineup) }}</p>
      <div class="flex min-h-9 items-center gap-3 border-t border-line/70 px-4 py-1.5 text-sm sm:min-h-11" :class="match.broadcastLive || replay ? 'justify-between' : 'justify-center'">
        <RouterLink
          :to="`/matches/${match.id}`"
          class="min-w-0 truncate after:absolute after:inset-0 after:z-[1] focus-visible:outline-none focus-visible:after:shadow-[inset_0_0_0_2px_var(--color-accent)]"
        >
          <span class="sr-only">{{ label }}: </span>
          <template v-if="match.timeTbd && !settled && !off">Time TBD <span class="text-muted">· by {{ formatLocalDay(match.scheduledAt) }}</span></template>
          <template v-else-if="word">{{ word }} <span class="text-muted">· {{ formatLocalDay(match.scheduledAt) }}</span></template>
          <LeagueTime v-else :iso="match.scheduledAt" />
        </RouterLink>
        <RouterLink
          v-if="match.broadcastLive"
          :to="{ path: '/watch', query: { match: match.id } }"
          class="chamfer chamfer-sm ring-focus relative z-10 shrink-0 bg-accent px-3 py-1 font-heading text-xs tracking-wider whitespace-nowrap text-on-accent [--chamfer-line:var(--color-accent)] hover:bg-accent-strong"
        >
          <span aria-hidden="true">●</span> LIVE · Watch<span class="sr-only"> {{ match.home.name }} vs {{ match.away.name }} live</span>
        </RouterLink>
        <RouterLink v-else-if="replay === 'page'" :to="{ path: `/matches/${match.id}`, hash: '#replay' }" class="link relative z-10 shrink-0 text-xs">
          Replay<span class="sr-only"> of {{ match.home.name }} vs {{ match.away.name }}</span>
        </RouterLink>
        <a v-else-if="replay === 'link'" :href="match.broadcastUrl!" target="_blank" rel="noopener noreferrer" class="link relative z-10 shrink-0 text-xs">
          Replay<span class="sr-only"> of {{ match.home.name }} vs {{ match.away.name }} (opens in a new tab)</span>
        </a>
      </div>
    </template>
  </article>
</template>

<style scoped>
/* Soft edges, so a logo on a solid square doesn't read as a box (same as TeamCard). */
.logo-art {
  mask-image: radial-gradient(closest-side, #000 82%, transparent 100%), linear-gradient(#000, #000);
  mask-size: 100% 100%, 76% 76%;
  mask-position: center;
  mask-repeat: no-repeat;
}
</style>
