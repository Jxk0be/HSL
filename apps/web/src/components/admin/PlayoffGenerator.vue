<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiSkeleton from '@/components/ui/UiSkeleton.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import type { AdminTeam, Division } from '@/composables/useSeasonAdmin'
import { usePlayoffBracket, usePlayoffSetup } from '@/composables/usePlayoffs'
import { useStandings } from '@/composables/useStats'
import { useToast } from '@/composables/useToast'
import { STAGES, SLOTS, defaultStageDates, type StageKey } from '@/lib/bracket'
import { addDays, formatLeagueTime, mondayOf, toZoned, zonedToUtc } from '@/lib/time'
import type { Database } from '@/types/database'

/**
 * Playoff setup (Admin and Staff): the top 8 by the standings (series win %, the same order as
 * Standings and the Leaderboard's Teams tab), adjustable, plus a deadline for each stage. Saving
 * creates the four winners' quarterfinals; every later match is created by the database once the
 * results that feed it are in (playoff_advance).
 */
const props = defineProps<{
  season: Database['public']['Tables']['seasons']['Row']
  divisions: Division[]
  teams: AdminTeam[]
  canEdit: boolean
}>()

const toast = useToast()
const seasonId = computed(() => props.season.id)
const { rows: standings, loading: standingsLoading } = useStandings(seasonId, null)
const { bracket, matches, loading: bracketLoading, reload } = usePlayoffBracket(seasonId)
const setup = usePlayoffSetup()
const tz = computed(() => props.season.timezone)

// ---- Seeds: every approved team in standings order; the first 8 are in --------------------
const order = ref<string[]>([])
watch(
  standings,
  (rows) => {
    const ranked = rows.map((r) => r.team_id)
    const rest = props.teams.map((t) => t.id).filter((id) => !ranked.includes(id))
    order.value = [...ranked, ...rest]
  },
  { immediate: true },
)
const rowOf = (id: string) => standings.value.find((r) => r.team_id === id)
const nameOf = (id: string) => props.teams.find((t) => t.id === id)?.name ?? rowOf(id)?.name ?? 'Unknown'
const changedFromStandings = computed(() => order.value.slice(0, 8).some((id, i) => standings.value[i]?.team_id !== id))
function move(i: number, dir: -1 | 1) {
  const j = i + dir
  if (j < 0 || j >= order.value.length) return
  const next = [...order.value]
  ;[next[i], next[j]] = [next[j]!, next[i]!]
  order.value = next
}

// ---- Deadlines: a date per stage, one time (the season's deadline time), Eastern ------------
const firstMonday = computed(() =>
  props.season.starts_on ? addDays(mondayOf(props.season.starts_on), props.season.regular_weeks * 7) : '',
)
const dates = ref<Record<StageKey, string>>({} as Record<StageKey, string>)
const time = ref(props.season.play_by_time.slice(0, 5))
function resetDates() {
  if (firstMonday.value) dates.value = defaultStageDates(firstMonday.value, addDays)
}
watch(firstMonday, resetDates, { immediate: true })
const deadlineIso = (key: StageKey) => (dates.value[key] ? zonedToUtc(dates.value[key], time.value, tz.value).toISOString() : '')

const problem = computed(() => {
  if (order.value.length < 8) return `The playoffs need 8 approved teams; this season has ${order.value.length}.`
  for (const st of STAGES) if (!dates.value[st.key]) return `Pick a date for the ${st.label.toLowerCase()}.`
  const at = STAGES.map((st) => Date.parse(deadlineIso(st.key)))
  if (at.some((t, i) => i > 0 && t < at[i - 1]!)) return 'Each stage’s deadline has to be on or after the one before it.'
  return null
})

const replacing = ref(false)
async function save() {
  if (problem.value) return toast.error(problem.value)
  const deadlines = Object.fromEntries(STAGES.map((st) => [st.key, deadlineIso(st.key)])) as Record<StageKey, string>
  const r = await setup.generate(props.season.id, order.value.slice(0, 8), deadlines, replacing.value)
  if (!r.ok) return toast.error(r.message)
  toast.success(replacing.value ? 'Bracket set up again.' : 'Bracket set. The winners’ quarterfinals are on the schedule.')
  replacing.value = false
  await reload()
}
function startOver() {
  if (!bracket.value) return
  // Prefill with what's saved so only the changes need making.
  order.value = [...bracket.value.seeds.map((t) => t.id), ...order.value.filter((id) => !bracket.value!.seeds.some((t) => t.id === id))]
  for (const st of STAGES) {
    const iso = bracket.value.deadlines[st.key]
    if (iso) {
      const z = toZoned(iso, tz.value)
      dates.value[st.key] = z.date
      time.value = z.time
    }
  }
  replacing.value = true
}

// ---- The saved bracket ---------------------------------------------------------------
const played = computed(() => matches.value.some((m) => m.status !== 'scheduled' && m.status !== 'cancelled'))
const slotRows = computed(() =>
  SLOTS.map((d) => ({ def: d, match: matches.value.find((m) => m.slot === d.slot && m.status !== 'cancelled') ?? null })).filter(
    (r) => r.match || r.def.slot !== 'GF2',
  ),
)
const loading = computed(() => standingsLoading.value || bracketLoading.value)
</script>

<template>
  <div class="flex flex-col gap-6">
    <p class="text-sm text-muted">
      Top 8, double elimination: a team is out after two series losses. Every series is best of 3 except the grand final,
      which is best of 5; if the losers-bracket team wins it, a second best-of-5 (the reset) decides the title. The better
      seed is home and picks the first map; in the finals the winners-bracket team is home.
    </p>

    <UiSkeleton v-if="loading" :lines="8" />

    <!-- Saved bracket -->
    <template v-else-if="bracket && !replacing">
      <section aria-labelledby="po-seeds" class="flex flex-col gap-3">
        <div class="flex flex-wrap items-end justify-between gap-3">
          <h3 id="po-seeds" class="font-heading text-xl">Seeds</h3>
          <span class="flex flex-wrap gap-2">
            <UiButton size="sm" variant="secondary" to="/playoffs">View bracket</UiButton>
            <UiButton v-if="canEdit && !played" size="sm" variant="ghost" @click="startOver">Start over</UiButton>
          </span>
        </div>
        <ol class="chamfer relative grid grid-cols-1 divide-y divide-line border border-line bg-surface sm:grid-cols-2 sm:divide-y-0">
          <li v-for="(t, i) in bracket.seeds" :key="t.id" class="flex items-center gap-3 px-4 py-2 text-sm sm:border-b sm:border-line">
            <span class="tnum w-6 text-muted">{{ i + 1 }}</span>
            <span class="flex-1">{{ t.name }}</span>
          </li>
        </ol>
        <p v-if="played" class="text-xs text-muted">Playoff matches have been played, so the bracket can’t start over. Fix single matches on the Scheduling page or Content → Matches.</p>
      </section>

      <section aria-labelledby="po-matches" class="flex flex-col gap-3">
        <h3 id="po-matches" class="font-heading text-xl">Matches</h3>
        <ul class="chamfer relative flex flex-col divide-y divide-line border border-line bg-surface">
          <li v-for="r in slotRows" :key="r.def.slot" class="flex flex-wrap items-center gap-x-3 gap-y-1 px-4 py-2.5 text-sm">
            <span class="w-44 shrink-0 text-muted">{{ r.def.name }}<template v-if="r.def.bestOf === 5"> (Bo5)</template></span>
            <template v-if="r.match">
              <RouterLink :to="`/matches/${r.match.id}`" class="min-w-0 flex-1 link-hover">{{ r.match.home.name }} <span class="text-muted">vs</span> {{ r.match.away.name }}</RouterLink>
              <UiBadge v-if="r.match.winnerTeamId" variant="win">{{ r.match.winnerTeamId === r.match.home.id ? r.match.home.tag : r.match.away.tag }} won</UiBadge>
              <span v-else class="text-xs text-muted">{{ r.match.timeTbd ? 'Time TBD' : formatLeagueTime(r.match.scheduledAt, season.timezone) }}</span>
            </template>
            <span v-else class="flex-1 text-faint">Waiting for earlier results</span>
            <span class="w-full text-xs text-faint sm:w-auto">
              Deadline {{ bracket.deadlines[r.def.stage] ? formatLeagueTime(bracket.deadlines[r.def.stage]!, season.timezone) : '—' }}
            </span>
          </li>
        </ul>
        <p class="text-xs text-muted">
          Each match appears here and in Discord once both its teams are known. Set times, extend a deadline or record a
          forfeit on the Scheduling page; a changed result re-pairs any later match that hasn’t started.
        </p>
      </section>
    </template>

    <UiEmptyState
      v-else-if="order.length < 8"
      title="Not enough teams for the bracket"
      :description="`The playoffs need 8 approved teams; this season has ${order.length}.`"
    />

    <!-- Set up (or start over) -->
    <template v-else>
      <section aria-labelledby="po-seed-edit" class="flex flex-col gap-3">
        <h3 id="po-seed-edit" class="font-heading text-xl">{{ replacing ? 'Start over: seeds' : 'Seeds' }}</h3>
        <p class="text-sm text-muted">
          From the standings: series win %, then map differential, head-to-head and deciding-map rounds. The top 8 make it;
          move teams with the arrows if a tie needs an admin decision.
        </p>
        <ol class="chamfer relative flex flex-col divide-y divide-line border border-line bg-surface">
          <li
            v-for="(id, i) in order"
            :key="id"
            class="flex flex-wrap items-center gap-3 px-4 py-2 text-sm"
            :class="[i >= 8 ? 'text-faint' : '', i === 8 ? 'border-t-2 border-t-line-strong' : '']"
          >
            <span class="tnum w-6 text-muted">{{ i < 8 ? i + 1 : '–' }}</span>
            <span class="min-w-32 flex-1">{{ nameOf(id) }}</span>
            <span v-if="rowOf(id)" class="tnum text-xs text-muted">{{ rowOf(id)!.wins }}–{{ rowOf(id)!.losses }} · {{ rowOf(id)!.win_pct }}%</span>
            <UiBadge v-if="rowOf(id)?.needs_admin_decision" variant="accent">Tied: admin decides</UiBadge>
            <span v-if="canEdit" class="flex gap-1">
              <UiButton size="sm" variant="ghost" :disabled="i === 0" @click="move(i, -1)">↑<span class="sr-only"> Move {{ nameOf(id) }} up</span></UiButton>
              <UiButton size="sm" variant="ghost" :disabled="i === order.length - 1" @click="move(i, 1)">↓<span class="sr-only"> Move {{ nameOf(id) }} down</span></UiButton>
            </span>
          </li>
        </ol>
        <p v-if="changedFromStandings" class="card-accent border border-line bg-surface-2 px-4 py-2 text-sm">
          The seeds differ from the standings order. That’s fine for a tie the rules leave to admins; the public log shows the seeds you save.
        </p>
      </section>

      <section aria-labelledby="po-deadlines" class="flex flex-col gap-3">
        <div class="flex flex-wrap items-end justify-between gap-3">
          <h3 id="po-deadlines" class="font-heading text-xl">Deadlines</h3>
          <UiButton size="sm" variant="ghost" @click="resetDates">Use the default dates</UiButton>
        </div>
        <p class="text-sm text-muted">
          Two rounds a week: a Thursday and a Sunday deadline for three weeks, starting the Monday after the regular season
          ({{ firstMonday || 'set the season start first' }}). Teams pick their own times; like the regular season, the
          deadline is a rule staff enforce, nothing forfeits automatically.
        </p>
        <ul class="chamfer relative flex flex-col divide-y divide-line border border-line bg-surface">
          <li v-for="st in STAGES" :key="st.key" class="grid grid-cols-1 items-center gap-2 px-4 py-2.5 sm:grid-cols-[1fr_11rem]">
            <span>
              <span class="block text-sm font-medium">{{ st.label }}</span>
              <span class="block text-xs text-muted">{{ st.hint }}</span>
            </span>
            <UiInput v-model="dates[st.key]" type="date" :label="`${st.label} deadline (ET)`" hide-label :disabled="!canEdit" />
          </li>
        </ul>
        <div class="w-44">
          <UiInput v-model="time" type="time" label="Deadline time (ET)" :disabled="!canEdit" />
        </div>
      </section>

      <div v-if="canEdit" class="flex flex-col gap-3">
        <p v-if="problem" class="text-sm text-loss" role="alert">{{ problem }}</p>
        <span class="flex flex-wrap gap-2">
          <UiButton variant="accent" :loading="setup.busy.value" :disabled="!!problem" @click="save">
            {{ replacing ? 'Save the new bracket' : 'Set the bracket' }}
          </UiButton>
          <UiButton v-if="replacing" variant="ghost" @click="replacing = false">Cancel</UiButton>
        </span>
        <PublicLogNotice />
      </div>
    </template>
  </div>
</template>
