<script setup lang="ts">
import { computed, onBeforeUnmount, ref, watch } from 'vue'
import MapRowArt from '@/components/maps/MapRowArt.vue'
import UiButton from '@/components/ui/UiButton.vue'
import VetoLineup from './VetoLineup.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import { clockText, currentAction, currentTurn, modeBoard, playedText, sideSummary, turnTeamId, turnText, turnTime, type Veto } from '@/lib/veto'

/**
 * The map veto, live: whose turn it is, the countdown, the choice (two taps: choose, then confirm)
 * for the captain on the clock, and every turn so far. Finished, it's the lineup.
 */
const props = withDefaults(
  defineProps<{
    veto: Veto
    home: { id: string; tag: string; name: string }
    away: { id: string; tag: string; name: string }
    /** The viewer's team when they captain or co-captain a side. */
    captainOf?: string | null
    /** Server clock minus this device's, in ms. */
    skew?: number
    busy?: boolean
    art?: ReadonlyMap<string, string>
  }>(),
  { captainOf: null, skew: 0, busy: false, art: undefined },
)
const emit = defineEmits<{ act: [position: number, choice: string]; expired: [] }>()

const tags = computed(() => ({ [props.home.id]: props.home.tag, [props.away.id]: props.away.tag }))
const running = computed(() => props.veto.status === 'running')
const upId = computed(() => turnTeamId(props.veto))
const up = computed(() => (upId.value === props.home.id ? props.home : props.away))
const action = computed(() => currentAction(props.veto))
const turn = computed(() => currentTurn(props.veto))
const myTurn = computed(() => running.value && !props.veto.paused && Boolean(upId.value) && props.captainOf === upId.value)
const letter = (teamId: string) => (props.veto.teamAId ? (props.veto.teamAId === teamId ? 'Team A' : 'Team B') : null)

const choices = computed<{ value: string; label: string; hint: string }[]>(() => {
  if (action.value === 'choose') return (['A', 'B'] as const).map((s) => ({ value: s, label: `Team ${s}`, hint: sideSummary(props.veto.turns, s) }))
  if (action.value === 'side') return ['1', '2'].map((s) => ({ value: s, label: `Team ${s}`, hint: `Your lobby slot on map ${turn.value?.map}` }))
  return []
})
const board = computed(() => (turn.value && action.value !== 'side' ? modeBoard(props.veto, turn.value.modeId) : []))

// ---- Choice: tap to choose, then confirm --------------------------------------------------------
const chosen = ref<string | null>(null)
watch(() => props.veto.position, () => (chosen.value = null))
const confirmLabel = computed(() => {
  const c = chosen.value
  if (!c) return 'Choose one'
  const map = board.value.find((m) => m.mapId === c)
  if (map) return `${action.value === 'ban' ? 'Ban' : 'Pick'} ${map.map}`
  return action.value === 'choose' ? `Be Team ${c}` : `Play as Team ${c}`
})
function confirm() {
  if (chosen.value) emit('act', props.veto.position, chosen.value)
}

// ---- Countdown ------------------------------------------------------------------------------------
const now = ref(Date.now())
const left = computed(() => (props.veto.endsAt ? Math.max(0, Math.ceil((new Date(props.veto.endsAt).getTime() - now.value - props.skew) / 1000)) : null))
let asked = 0
const timer = setInterval(() => {
  now.value = Date.now()
  // Out of time: ask the server to play the turn, again every 2 seconds until it has.
  if (running.value && left.value === 0 && now.value - asked > 2000) {
    asked = now.value
    emit('expired')
  }
}, 250)
onBeforeUnmount(() => clearInterval(timer))
const clock = computed(() => (left.value === null ? '' : clockText(left.value)))
/** Regular season: how long each team has taken, to the minute. */
const early = computed(() => props.veto.early)
const spent = computed(() => {
  const t = turnTime(props.veto, now.value + props.skew)
  return [
    { ...props.home, seconds: t.home, more: t.home > t.away },
    { ...props.away, seconds: t.away, more: t.away > t.home },
  ]
})
const minutes = (s: number) => (s < 3600 ? `${Math.floor(s / 60)} min` : clockText(s))
const other = computed(() => (upId.value === props.home.id ? props.away : props.home))
const log = computed(() => [...props.veto.played].reverse())
</script>

<template>
  <section
    id="veto"
    aria-labelledby="veto-title"
    class="chamfer relative scroll-mt-20 border bg-surface p-4 sm:p-6"
    :class="myTurn ? 'card-accent border-accent [--chamfer-line:var(--color-accent)]' : 'border-line'"
  >
    <div class="flex items-start justify-between gap-4">
      <div class="min-w-0">
        <h2 id="veto-title" class="eyebrow-line text-muted">Map veto</h2>
        <p class="mt-2 font-heading text-2xl leading-tight sm:text-3xl" role="status">
          <template v-if="!running">The maps are set</template>
          <template v-else-if="veto.paused">Paused by League Staff</template>
          <template v-else-if="myTurn">Your turn: {{ turnText(turn, veto.lineup) }}</template>
          <template v-else>{{ up.name }}’s turn</template>
        </p>
        <p v-if="running" class="mt-1 text-sm text-muted">
          <template v-if="!myTurn">{{ up.tag }}: {{ turnText(turn, veto.lineup) }}. </template>
          <template v-if="action === 'choose'">{{ veto.coinFlip ? `${up.tag} won the coin flip.` : `${up.tag} is the higher seed.` }}</template>
          <template v-else>Turn <span class="tnum">{{ veto.position }}</span> of <span class="tnum">{{ veto.turns.length }}</span>.</template>
          <template v-if="myTurn && !early"> When time runs out, the choice is random.</template>
        </p>
      </div>
      <p v-if="running && clock" class="tnum shrink-0 text-4xl font-bold" :class="[early ? 'sm:text-4xl' : 'sm:text-5xl', (left ?? 0) <= (early ? 7200 : 10) ? 'text-accent' : 'text-text']" role="timer" :aria-label="early ? `${clock} left` : `${left} seconds left`">{{ clock }}</p>
    </div>

    <!-- Regular season: the cutoff and each team's turn time -->
    <div v-if="running && early && !veto.paused" class="mt-4 border border-line bg-bg/40 px-4 py-3 text-sm">
      <p v-if="early.controlTeamId" class="text-muted">
        Time ran out and {{ other.tag }} had used more of it, so <strong class="text-text">{{ up.tag }} chooses every map and side that’s left</strong>.
        Anything not chosen by <LeagueTime :iso="early.randomAt" class="text-text" /> is random.
      </p>
      <template v-else>
        <p class="text-muted">
          Finish by <LeagueTime :iso="early.cutoffAt" class="font-semibold text-text" />. If it isn’t done then, the team that used more turn time
          loses its turns, and the other team chooses the rest.
        </p>
        <dl class="mt-3 flex flex-wrap gap-x-8 gap-y-2" aria-label="Turn time used">
          <div v-for="t in spent" :key="t.id" class="flex items-baseline gap-2">
            <dt class="eyebrow text-muted">{{ t.tag }}</dt>
            <dd class="tnum text-lg" :class="t.more ? 'text-text' : 'text-muted'">{{ minutes(t.seconds) }}</dd>
            <dd v-if="t.more" class="text-xs text-muted">more so far</dd>
          </div>
        </dl>
      </template>
    </div>

    <!-- The choice -->
    <template v-if="running && !veto.paused">
      <ul v-if="board.length" class="mt-4 grid grid-cols-2 gap-2 sm:grid-cols-3" :aria-label="`${turn?.mode} maps`">
        <li v-for="m in board" :key="m.mapId">
          <component
            :is="myTurn && !m.used ? 'button' : 'div'"
            :type="myTurn && !m.used ? 'button' : undefined"
            :aria-pressed="myTurn && !m.used ? chosen === m.mapId : undefined"
            class="chamfer chamfer-sm ring-focus relative isolate flex min-h-16 w-full flex-col justify-center overflow-hidden border px-3 py-2 text-left [text-shadow:0_1px_8px_rgb(0_0_0/0.85)] sm:min-h-20"
            :class="[
              chosen === m.mapId && myTurn ? 'border-text [--chamfer-line:var(--color-text)]' : 'border-line [--chamfer-line:var(--color-line)]',
              myTurn && !m.used ? 'cursor-pointer hover:border-muted' : '',
            ]"
            @click="myTurn && !m.used && (chosen = m.mapId)"
          >
            <MapRowArt :name="m.map" :image-url="art?.get(m.mapId)" :dim="Boolean(m.used)" />
            <span class="truncate font-heading text-lg leading-tight sm:text-xl" :class="m.used ? 'text-muted' : ''" :style="m.used?.action === 'ban' ? 'text-decoration: line-through' : undefined">{{ m.map }}</span>
            <span v-if="m.used" class="text-xs" :class="m.used.action === 'ban' ? 'text-loss' : 'text-win'">
              {{ m.used.action === 'ban' ? 'Banned' : `Map ${m.used.mapNumber}` }}<template v-if="m.used.teamId"> · {{ tags[m.used.teamId] }}</template>
            </span>
            <span v-else-if="chosen === m.mapId && myTurn" class="text-xs">Chosen</span>
          </component>
        </li>
      </ul>
      <div v-else-if="myTurn" class="mt-4 grid grid-cols-1 gap-2 sm:grid-cols-2">
        <button
          v-for="c in choices"
          :key="c.value"
          type="button"
          :aria-pressed="chosen === c.value"
          class="chamfer chamfer-sm ring-focus relative cursor-pointer border px-4 py-3 text-left"
          :class="chosen === c.value ? 'border-text bg-surface-2 [--chamfer-line:var(--color-text)]' : 'border-line [--chamfer-line:var(--color-line)] hover:border-muted'"
          @click="chosen = c.value"
        >
          <span class="block font-heading text-xl">{{ c.label }}</span>
          <span class="block text-sm text-muted">{{ c.hint }}</span>
        </button>
      </div>
      <UiButton v-if="myTurn" class="mt-4 w-full sm:w-auto" variant="accent" :disabled="!chosen" :loading="busy" @click="confirm">{{ confirmLabel }}</UiButton>
    </template>

    <VetoLineup v-if="veto.lineup.length" class="mt-5" :lineup="veto.lineup" :tags="tags" :art="art" />

    <details v-if="log.length" class="group mt-4 text-sm" :open="running || undefined">
      <summary class="link inline-block cursor-pointer">Every turn</summary>
      <ol class="mt-2 flex flex-col gap-1" reversed>
        <li v-for="p in log" :key="p.position" class="flex flex-wrap gap-x-2">
          <span v-if="p.teamId" class="font-semibold">{{ tags[p.teamId] }}</span>
          <span class="text-muted">
            <template v-if="letter(p.teamId) && p.action !== 'choose'">({{ letter(p.teamId) }}) </template>{{ playedText(p) }}<template v-if="p.auto"> (random)</template><template v-else-if="p.byStaff"> (League Staff)</template>
          </span>
        </li>
      </ol>
    </details>
  </section>
</template>
