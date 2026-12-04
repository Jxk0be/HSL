<script setup lang="ts">
import { computed } from 'vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiSkeleton from '@/components/ui/UiSkeleton.vue'
import UiButton from '@/components/ui/UiButton.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import { buildDoubleBracket, champion, type BracketColumn, type BracketMatchIn, type BracketTeam } from '@/lib/bracket'
import { winsNeeded } from '@/lib/reporting'

/**
 * The double-elimination bracket: champion banner, the winners bracket, the losers bracket and
 * the grand final (plus the reset once it's played). Each section scrolls sideways on phones.
 */
const props = defineProps<{
  matches: BracketMatchIn[]
  /** Teams in seed order; empty until staff set the bracket up. */
  seeds: BracketTeam[]
  seasonName: string
  loading: boolean
}>()

const view = computed(() => buildDoubleBracket(props.matches, props.seeds))
const winner = computed(() => champion(props.matches))
const seedOf = computed(() => new Map(props.seeds.map((t, i) => [t.id, i + 1])))
const sections = computed<{ id: string; title: string; note?: string; columns: BracketColumn[] }[]>(() => [
  { id: 'winners', title: 'Winners bracket', columns: view.value.winners },
  { id: 'losers', title: 'Losers bracket', note: 'One more loss and a team is out.', columns: view.value.losers },
  {
    id: 'final',
    title: 'Grand final',
    note: 'Best of 5. If the losers-bracket team wins, a second best-of-5 decides it (bracket reset).',
    columns: view.value.final,
  },
])

type Side = 'home' | 'away'
// A forfeit stores no series: the team that went through shows a clean sweep (2, or 3 in a best-of-5).
const score = (m: BracketMatchIn, side: Side) =>
  m.status === 'forfeit' ? (m.winnerTeamId === m[side].id ? winsNeeded(m.bestOf) : 0) : side === 'home' ? m.homeSeries : m.awaySeries
const won = (m: BracketMatchIn, side: Side) => m.winnerTeamId !== null && m.winnerTeamId === m[side].id
const lost = (m: BracketMatchIn, side: Side) => m.winnerTeamId !== null && m.winnerTeamId !== m[side].id
</script>

<template>
  <div class="flex flex-col gap-8">
    <div
      v-if="winner"
      class="chamfer texture-crack card-accent relative flex items-center gap-4 border border-line-strong bg-surface px-5 py-4 [--card-accent:var(--color-text)] [--chamfer-line:var(--color-line-strong)]"
      role="status"
    >
      <TeamLogo :tag="winner.tag" :name="winner.name" :logo-url="winner.logoUrl" size="lg" decorative />
      <div>
        <p class="eyebrow-line text-muted">{{ seasonName }} champions</p>
        <RouterLink :to="`/teams/${winner.id}`" class="font-heading text-3xl link-hover">{{ winner.name }}</RouterLink>
      </div>
    </div>

    <UiSkeleton v-if="loading" :lines="6" />
    <UiEmptyState
      v-else-if="!seeds.length"
      title="The bracket isn't set yet"
      description="The top 8 teams make the playoffs once the regular season ends. Check the standings to see who's in."
    >
      <UiButton to="/standings" variant="secondary">Standings</UiButton>
    </UiEmptyState>

    <template v-else>
      <section v-for="sec in sections" :key="sec.id" :aria-labelledby="`bracket-${sec.id}`" class="flex flex-col gap-3">
        <div>
          <h2 :id="`bracket-${sec.id}`" class="font-heading text-2xl">{{ sec.title }}</h2>
          <p v-if="sec.note" class="text-sm text-muted">{{ sec.note }}</p>
        </div>
        <div class="-mx-4 overflow-x-auto px-4 pb-2 sm:mx-0 sm:px-0" tabindex="0" :aria-label="sec.title">
          <ol class="grid min-w-max auto-cols-[16rem] grid-flow-col gap-6">
            <li v-for="c in sec.columns" :key="c.title" class="flex flex-col">
              <h3 class="eyebrow-line mb-3 text-muted">{{ c.title }}</h3>
              <ol class="flex flex-1 flex-col justify-around gap-4">
                <li v-for="slot in c.slots" :key="slot.def.slot">
                  <component
                    :is="slot.match ? 'RouterLink' : 'div'"
                    :to="slot.match ? `/matches/${slot.match.id}` : undefined"
                    class="chamfer chamfer-sm relative block overflow-hidden border border-line bg-surface"
                    :class="slot.match ? 'ring-focus hover:border-line-strong hover:bg-surface-2' : 'border-dashed'"
                    :aria-label="slot.match ? `${slot.def.name}: ${slot.match.home.name} vs ${slot.match.away.name}` : undefined"
                  >
                    <p class="flex items-center justify-between border-b border-line px-3 py-1 text-[0.7rem] text-faint">
                      <span>{{ slot.def.short }}</span>
                      <span v-if="slot.def.bestOf === 5">Best of 5</span>
                    </p>
                    <template v-if="slot.match">
                      <div
                        v-for="side in ['home', 'away'] as const"
                        :key="side"
                        class="flex items-center gap-2 px-3 py-2"
                        :class="[side === 'away' ? 'border-t border-line' : '', lost(slot.match, side) ? 'text-faint' : '']"
                      >
                        <span class="tnum w-4 text-xs text-muted">{{ seedOf.get(slot.match[side].id) ?? '' }}</span>
                        <TeamLogo :tag="slot.match[side].tag" :name="slot.match[side].name" :logo-url="slot.match[side].logoUrl" size="sm" decorative />
                        <span class="min-w-0 flex-1 truncate text-sm" :class="won(slot.match, side) ? 'font-medium text-text' : ''">{{ slot.match[side].name }}</span>
                        <span class="tnum text-lg font-bold" :class="won(slot.match, side) ? 'text-text' : 'text-faint'">{{ score(slot.match, side) ?? '' }}</span>
                      </div>
                      <p v-if="!slot.match.winnerTeamId" class="border-t border-line px-3 py-1.5 text-xs text-muted">
                        <template v-if="slot.match.timeTbd">Time TBD · by <LeagueTime :iso="slot.match.scheduledAt" /></template>
                        <LeagueTime v-else :iso="slot.match.scheduledAt" />
                      </p>
                    </template>
                    <template v-else>
                      <p class="px-3 py-2 text-sm text-faint">{{ slot.homeLabel }}</p>
                      <p class="border-t border-dashed border-line px-3 py-2 text-sm text-faint">{{ slot.awayLabel }}</p>
                    </template>
                  </component>
                </li>
              </ol>
            </li>
          </ol>
        </div>
      </section>
    </template>
  </div>
</template>
