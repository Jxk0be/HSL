<script setup lang="ts">
import { site } from '@/config/site'
import { computed, ref } from 'vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import UiButton from '@/components/ui/UiButton.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import BannedTag from '@/components/team/BannedTag.vue'
import { useTeamBans } from '@/composables/useTeamBans'
import ResultEditorModal from '@/components/admin/ResultEditorModal.vue'
import { useAuthStore } from '@/stores/auth'
import { useRecusal } from '@/composables/useAdmin'
import { buildBracket, champion, isBye, type BracketMatchIn, type BracketTeam, type PlayoffTimes } from '@/lib/bracket'
import { canPickTime } from '@/lib/matchTime'
import { winsNeeded } from '@/lib/reporting'

/**
 * The single-elimination bracket, played in one night: champion banner, then quarterfinals,
 * semifinals and the final side by side (scrolls sideways on phones). Admin and Staff (not on
 * either team) get Score and Stats under each match to update it as the night goes. In rounds 1 and 2
 * the two teams' captains get a button to the match page, where they agree on their own time (rule 6.8).
 */
const props = defineProps<{
  matches: BracketMatchIn[]
  /** Teams in seed order; empty until an Admin sets the bracket up. */
  seeds: BracketTeam[]
  seasonName: string
  /** One of several divisions' brackets. */
  division?: boolean
  loading: boolean
  times?: PlayoffTimes
}>()
const emit = defineEmits<{ changed: [] }>()
const bans = useTeamBans()

const auth = useAuthStore()
const { isRecused } = useRecusal()
const columns = computed(() => buildBracket(props.matches, props.seeds))
const winner = computed(() => champion(props.matches))
const seedOf = computed(() => new Map(props.seeds.map((t, i) => [t.id, i + 1])))
const canScore = (m: BracketMatchIn) => auth.isAdmin && !isRecused(m.home.id, m.away.id)

type Side = 'home' | 'away'
// A forfeit stores no series: the team that went through shows a clean sweep (2, 3 or 4 by best-of).
const score = (m: BracketMatchIn, side: Side) =>
  m.status === 'forfeit' ? (m.winnerTeamId === m[side].id ? winsNeeded(m.bestOf) : 0) : side === 'home' ? m.homeSeries : m.awaySeries
const won = (m: BracketMatchIn, side: Side) => m.winnerTeamId !== null && m.winnerTeamId === m[side].id
const lost = (m: BracketMatchIn, side: Side) => m.winnerTeamId !== null && m.winnerTeamId !== m[side].id
/** The viewer captains one side of a round 1 or 2 match whose time can still move (the match page has the form). */
const canSchedule = (m: BracketMatchIn) =>
  canPickTime({ ...m, playBy: m.playBy ?? null, stage: 'playoff' }) &&
  Boolean(auth.team?.isCaptain || auth.team?.isCoCaptain) &&
  (auth.team?.id === m.home.id || auth.team?.id === m.away.id)
const started = (m: BracketMatchIn) => Date.parse(m.scheduledAt) <= Date.now()

const editing = ref<BracketMatchIn | null>(null)
const editorOpen = ref(false)
function openScore(m: BracketMatchIn) {
  editing.value = m
  editorOpen.value = true
}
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

    <UiLoader v-if="loading" size="panel" />
    <UiEmptyState
      v-else-if="!seeds.length"
      :title="site.playoffsTbd ? 'Playoffs: TBD' : 'The bracket isn\'t set yet'"
      :description="site.playoffsTbd ? 'The format, dates and who qualifies will be announced here and in Discord.' : `The top 8 teams${division ? ' of the division' : ''} make the playoffs once the regular season ends. Check the standings to see who's in.`"
    >
      <UiButton to="/standings" variant="secondary">Standings</UiButton>
    </UiEmptyState>

    <section v-else aria-labelledby="bracket-title" class="flex flex-col gap-3">
      <div>
        <h2 id="bracket-title" class="font-heading text-2xl">Bracket</h2>
        <p class="text-sm text-muted">
          One night, single elimination<template v-if="times?.start">: round 1 starts <LeagueTime :iso="times.start" /></template
          ><template v-if="times?.start_by">, by <LeagueTime :iso="times.start_by" short /> at the latest</template>. The
          two teams in a round 1 or round 2 match can agree on another time, up to 6 PM ET on the playoff day, on its match
          page or with /schedule in Discord. Otherwise each later round is played straight after the one before.
        </p>
      </div>
      <div class="-mx-4 overflow-x-auto px-4 pb-2 sm:mx-0 sm:px-0" tabindex="0" aria-label="Playoff bracket">
        <ol class="grid auto-cols-[minmax(16rem,1fr)] grid-flow-col gap-8">
          <li v-for="c in columns" :key="c.title" class="flex flex-col">
            <h3 class="eyebrow-line mb-4 text-base! text-text sm:text-lg!">{{ c.title }}</h3>
            <ol class="flex flex-1 flex-col">
              <li v-for="(slot, i) in c.slots" :key="slot.def.slot" class="relative flex flex-1 flex-col justify-center gap-1.5 py-2">
                <!-- Lines to the next round: each pair meets halfway in the gap between the columns. -->
                <template v-if="c.slots.length > 1">
                  <span class="absolute top-1/2 left-full h-px w-4 bg-line-strong" aria-hidden="true" />
                  <span class="absolute left-[calc(100%+1rem)] h-1/2 w-px bg-line-strong" :class="i % 2 ? 'top-0' : 'top-1/2'" aria-hidden="true" />
                </template>
                <span v-if="slot.def.round > 1" class="absolute top-1/2 right-full h-px w-4 bg-line-strong" aria-hidden="true" />
                <component
                  :is="slot.match ? 'RouterLink' : 'div'"
                  :to="slot.match ? `/matches/${slot.match.id}` : undefined"
                  class="chamfer chamfer-sm relative block overflow-hidden border border-line bg-surface"
                  :class="slot.match ? 'ring-focus hover:border-muted hover:[--chamfer-line:var(--color-muted)]' : 'border-dashed'"
                  :aria-label="slot.match ? `${slot.def.name}: ${slot.match.home.name} vs ${slot.match.away.name}` : undefined"
                >
                  <p class="flex items-center justify-between border-b border-line px-3 py-1 text-[0.7rem] text-faint">
                    <span>{{ slot.def.short }}</span>
                    <span>{{ isBye(slot.def, seeds) ? 'Through to the semifinals' : `Best of ${slot.match?.bestOf ?? slot.def.bestOf}` }}</span>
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
                      <BannedTag :ban="bans.teamBan(slot.match[side].id)" size="xs" />
                      <span class="tnum text-lg font-bold" :class="won(slot.match, side) ? 'text-text' : 'text-faint'">{{ score(slot.match, side) ?? '' }}</span>
                    </div>
                    <p v-if="!slot.match.winnerTeamId" class="border-t border-line px-3 py-1.5 text-xs text-muted">
                      <template v-if="slot.def.round === 1 || !started(slot.match)"><LeagueTime :iso="slot.match.scheduledAt" /></template>
                      <template v-else>Up next: straight after the round before</template>
                    </p>
                  </template>
                  <template v-else>
                    <template v-for="side in ['home', 'away'] as const" :key="side">
                      <div
                        v-if="slot[`${side}Team`]"
                        class="flex items-center gap-2 px-3 py-2"
                        :class="side === 'away' ? 'border-t border-dashed border-line' : ''"
                      >
                        <span class="tnum w-4 text-xs text-muted">{{ seedOf.get(slot[`${side}Team`]!.id) ?? '' }}</span>
                        <TeamLogo
                          :tag="slot[`${side}Team`]!.tag"
                          :name="slot[`${side}Team`]!.name"
                          :logo-url="slot[`${side}Team`]!.logoUrl"
                          size="sm"
                          decorative
                        />
                        <span class="min-w-0 flex-1 truncate text-sm text-text">{{ slot[`${side}Team`]!.name }}</span>
                        <BannedTag :ban="bans.teamBan(slot[`${side}Team`]!.id)" size="xs" />
                      </div>
                      <p v-else class="px-3 py-2 text-sm text-faint" :class="side === 'away' ? 'border-t border-dashed border-line' : ''">
                        {{ side === 'home' ? slot.homeLabel : slot.awayLabel }}
                      </p>
                    </template>
                  </template>
                </component>
                <span v-if="slot.match && canSchedule(slot.match)">
                  <UiButton size="sm" :to="{ path: `/matches/${slot.match.id}`, hash: '#match-time' }">
                    Set the time<span class="sr-only"> for {{ slot.def.name }}</span>
                  </UiButton>
                </span>
                <span v-if="slot.match && canScore(slot.match)" class="flex gap-2">
                  <UiButton size="sm" variant="secondary" @click="openScore(slot.match)">
                    {{ slot.match.winnerTeamId ? 'Change score' : 'Enter score' }}<span class="sr-only"> for {{ slot.def.name }}</span>
                  </UiButton>
                  <UiButton v-if="slot.match.winnerTeamId || started(slot.match)" size="sm" variant="ghost" :to="`/caster/matches/${slot.match.id}`">
                    Stats<span class="sr-only"> for {{ slot.def.name }}</span>
                  </UiButton>
                </span>
              </li>
            </ol>
          </li>
        </ol>
      </div>
    </section>

    <ResultEditorModal v-if="auth.isAdmin" v-model="editorOpen" :match="editing" @saved="emit('changed')" />
  </div>
</template>
