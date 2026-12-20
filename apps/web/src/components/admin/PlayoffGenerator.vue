<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import type { AdminTeam, Division } from '@/composables/useSeasonAdmin'
import { usePlayoffBracket, usePlayoffSetup } from '@/composables/usePlayoffs'
import { useStandings } from '@/composables/useStats'
import { useToast } from '@/composables/useToast'
import { SLOTS, defaultPlayoffNight, isBye } from '@/lib/bracket'
import { addDays, formatLeagueTime, mondayOf, toZoned, zonedToUtc } from '@/lib/time'
import type { Database } from '@/types/database'

/**
 * Playoffs (Admins). The bracket builds itself: the moment the last regular-season match is
 * settled, the database seeds the standings' top 8 (series win %, the same order as Standings)
 * and creates the quarterfinals for the playoff night (playoff_auto_generate). Here Admins set the
 * night (round 1's start and the time it must start by), watch how many matches are left, and can
 * start over with other seeds (a tie left to an admin decision) until a playoff match is played.
 * With 2+ divisions each has its own bracket, made when that division is settled, on the same night.
 */
const props = defineProps<{
  season: Database['public']['Tables']['seasons']['Row']
  divisions: Division[]
  teams: AdminTeam[]
  canEdit: boolean
}>()

const toast = useToast()
const seasonId = computed(() => props.season.id)
const picked = ref('')
const divisionId = computed(() => (props.divisions.length >= 2 ? picked.value || props.divisions[0]!.id : null))
const division = computed({ get: () => divisionId.value ?? '', set: (id: string) => (picked.value = id) })
const divisionName = computed(() => props.divisions.find((d) => d.id === divisionId.value)?.name)
const teams = computed(() => props.teams.filter((t) => !divisionId.value || t.divisionId === divisionId.value))
/** 4 to 8 teams play: with fewer than 8 the top seeds get a bye. */
const size = computed(() => Math.min(8, bracket.value?.seeds.length ?? teams.value.length))
const { rows: standings, loading: standingsLoading } = useStandings(seasonId, divisionId)
const { bracket, matches, regularLeft, loading: bracketLoading, reload } = usePlayoffBracket(seasonId, divisionId)
const setup = usePlayoffSetup()
const tz = computed(() => props.season.timezone)

// ---- The night: one date, round 1's start and the time it must start by, Eastern ---------
const firstMonday = computed(() =>
  props.season.starts_on ? addDays(mondayOf(props.season.starts_on), props.season.regular_weeks * 7) : '',
)
const night = ref({ date: '', start: '20:30', startBy: '22:00' })
function loadNight() {
  const start = bracket.value?.times.start ?? props.season.playoffs_start_at
  const by = bracket.value?.times.start_by ?? props.season.playoffs_start_by
  if (start) {
    const z = toZoned(start, tz.value)
    night.value = { date: z.date, start: z.time, startBy: by ? toZoned(by, tz.value).time : '22:00' }
  } else {
    night.value = defaultPlayoffNight(firstMonday.value, addDays)
  }
}
watch([() => props.season, bracket, firstMonday], loadNight, { immediate: true })
const iso = (time: string) => (night.value.date && time ? zonedToUtc(night.value.date, time, tz.value).toISOString() : '')
const nightProblem = computed(() => {
  if (!night.value.date) return 'Pick the playoff date.'
  if (!night.value.start || !night.value.startBy) return 'Set when round 1 starts and the time it must start by.'
  if (Date.parse(iso(night.value.startBy)) < Date.parse(iso(night.value.start))) return 'The start-by time has to be at or after the start time.'
  return null
})
async function saveNight() {
  if (nightProblem.value) return toast.error(nightProblem.value)
  const r = await setup.setNight(props.season.id, { start: iso(night.value.start), start_by: iso(night.value.startBy) })
  if (!r.ok) return toast.error(r.message)
  toast.success(bracket.value ? 'Playoff night saved. The quarterfinals moved with it.' : 'Playoff night saved.')
  await reload()
}

// ---- Seeds: the standings order (projected until the bracket exists) -------------------
const order = ref<string[]>([])
watch(
  [standings, teams],
  ([rows]) => {
    const ranked = rows.map((r) => r.team_id)
    const rest = teams.value.map((t) => t.id).filter((id) => !ranked.includes(id))
    order.value = [...ranked, ...rest]
  },
  { immediate: true },
)
const rowOf = (id: string) => standings.value.find((r) => r.team_id === id)
const nameOf = (id: string) => props.teams.find((t) => t.id === id)?.name ?? rowOf(id)?.name ?? 'Unknown'
const changedFromSaved = computed(() => order.value.slice(0, size.value).some((id, i) => bracket.value?.seeds[i]?.id !== id))
function move(i: number, dir: -1 | 1) {
  const j = i + dir
  if (j < 0 || j >= order.value.length) return
  const next = [...order.value]
  ;[next[i], next[j]] = [next[j]!, next[i]!]
  order.value = next
}

// ---- Start over (other seeds) while nothing is played -------------------------------------
const replacing = ref(false)
watch(divisionId, () => (replacing.value = false))
function startOver() {
  if (!bracket.value) return
  order.value = [...bracket.value.seeds.map((t) => t.id), ...order.value.filter((id) => !bracket.value!.seeds.some((t) => t.id === id))]
  replacing.value = true
}
async function saveSeeds() {
  if (nightProblem.value) return toast.error(nightProblem.value)
  const r = await setup.generate(props.season.id, order.value.slice(0, size.value), { start: iso(night.value.start), start_by: iso(night.value.startBy) }, true)
  if (!r.ok) return toast.error(r.message)
  toast.success('Seeds saved. The quarterfinals were made again.')
  replacing.value = false
  await reload()
}

// ---- The saved bracket ---------------------------------------------------------------
const played = computed(() => matches.value.some((m) => m.status !== 'scheduled' && m.status !== 'cancelled'))
const slotRows = computed(() =>
  SLOTS.map((d) => ({ def: d, match: matches.value.find((m) => m.slot === d.slot && m.status !== 'cancelled') ?? null })),
)
const loading = computed(() => standingsLoading.value || bracketLoading.value)
</script>

<template>
  <div class="flex flex-col gap-6">
    <p class="text-sm text-muted">
      Top 8{{ divisionName ? ' of each division' : '' }}, single elimination, played in one night: 1 v 8, 4 v 5, 2 v 7 and 3 v 6, then the semifinals and the final.
      Quarterfinals are best of 3 (Hardpoint, S&D, Hijack), semifinals best of 5 and the final best of 7 (CDL order). The better seed is home and picks the first map.
      {{ divisionName ? "Each division's bracket" : 'The bracket' }} is made automatically the moment its last regular-season match is settled; score each match (and enter
      its stats) on the bracket as it ends.
    </p>

    <UiLoader v-if="loading" size="panel" />

    <template v-else>
      <!-- Playoff night -->
      <section aria-labelledby="po-night" class="flex flex-col gap-3">
        <h3 id="po-night" class="font-heading text-xl">Playoff night</h3>
        <p class="text-sm text-muted">
          The quarterfinals start at the start time, and each later match straight after the round before. The two teams in a
          round 1 or 2 match can agree on another time, no later than 6 PM ET on this date. Changing the night keeps times the teams agreed on.
          {{ divisionName ? 'Every division plays on this night. ' : '' }}Times are Eastern.
        </p>
        <div class="grid grid-cols-1 gap-3 sm:grid-cols-3">
          <UiInput v-model="night.date" type="date" label="Date (ET)" :disabled="!canEdit || played" />
          <UiInput v-model="night.start" type="time" label="Round 1 starts (ET)" :disabled="!canEdit || played" />
          <UiInput v-model="night.startBy" type="time" label="Round 1 must start by (ET)" :disabled="!canEdit || played" />
        </div>
        <div v-if="canEdit && !played && !replacing" class="flex flex-col gap-2">
          <p v-if="nightProblem" class="text-sm text-loss" role="alert">{{ nightProblem }}</p>
          <span><UiButton size="sm" variant="secondary" :loading="setup.busy.value" :disabled="!!nightProblem" @click="saveNight">Save playoff night</UiButton></span>
        </div>
      </section>

      <UiTabs v-if="divisionName" v-model="division" :tabs="divisions.map((d) => ({ value: d.id, label: d.name }))" label="Division" variant="pill" />

      <!-- Saved bracket -->
      <template v-if="bracket && !replacing">
        <section aria-labelledby="po-seeds" class="flex flex-col gap-3">
          <div class="flex flex-wrap items-end justify-between gap-3">
            <h3 id="po-seeds" class="font-heading text-xl">Seeds</h3>
            <span class="flex flex-wrap gap-2">
              <UiButton size="sm" variant="secondary" to="/playoffs">View bracket</UiButton>
              <UiButton v-if="canEdit && !played" size="sm" variant="ghost" @click="startOver">Change seeds</UiButton>
            </span>
          </div>
          <ol class="chamfer relative grid grid-cols-1 divide-y divide-line border border-line bg-surface sm:grid-cols-2 sm:divide-y-0">
            <li v-for="(t, i) in bracket.seeds" :key="t.id" class="flex items-center gap-3 px-4 py-2 text-sm sm:border-b sm:border-line">
              <span class="tnum w-6 text-muted">{{ i + 1 }}</span>
              <span class="flex-1">{{ t.name }}</span>
            </li>
          </ol>
          <p class="text-sm text-muted">
            Round 1 starts {{ bracket.times.start ? formatLeagueTime(bracket.times.start, season.timezone) : '—' }}<template v-if="bracket.times.start_by">
            and must start by {{ formatLeagueTime(bracket.times.start_by, season.timezone) }}</template>.
          </p>
          <p v-if="played" class="text-xs text-muted">Playoff matches have been played, so the seeds and night can’t change. Change a score on the bracket or Content → Matches.</p>
        </section>

        <section aria-labelledby="po-matches" class="flex flex-col gap-3">
          <h3 id="po-matches" class="font-heading text-xl">Matches</h3>
          <ul class="chamfer relative flex flex-col divide-y divide-line border border-line bg-surface">
            <li v-for="r in slotRows" :key="r.def.slot" class="flex flex-wrap items-center gap-x-3 gap-y-1 px-4 py-2.5 text-sm">
              <span class="w-44 shrink-0 text-muted">{{ r.def.name }}<template v-if="r.def.bestOf !== 3"> (Bo{{ r.def.bestOf }})</template></span>
              <template v-if="r.match">
                <RouterLink :to="`/matches/${r.match.id}`" class="min-w-0 flex-1 link-hover">{{ r.match.home.name }} <span class="text-muted">vs</span> {{ r.match.away.name }}</RouterLink>
                <UiBadge v-if="r.match.winnerTeamId" variant="win">{{ r.match.winnerTeamId === r.match.home.id ? r.match.home.tag : r.match.away.tag }} won</UiBadge>
                <span v-else class="text-xs text-muted">{{ r.def.round === 1 ? formatLeagueTime(r.match.scheduledAt, season.timezone) : 'Straight after the round before' }}</span>
              </template>
              <span v-else class="flex-1 text-faint">{{ isBye(r.def, bracket.seeds) ? `Bye: ${bracket.seeds[Number(r.def.home.slice(5)) - 1]?.name} goes through` : 'Waiting for earlier results' }}</span>
            </li>
          </ul>
          <p class="text-xs text-muted">
            Each match appears here and in Discord once both its teams are known. Enter scores and stats on the bracket
            (Playoffs page); a changed result re-pairs any later match that hasn’t started.
          </p>
        </section>
      </template>

      <!-- Change seeds (start over) -->
      <section v-else-if="bracket && replacing" aria-labelledby="po-seed-edit" class="flex flex-col gap-3">
        <h3 id="po-seed-edit" class="font-heading text-xl">Change seeds</h3>
        <p class="text-sm text-muted">
          Only for a tie the rules leave to an admin decision. Move teams with the arrows; saving makes the quarterfinals again and clears everyone's pick'em brackets.
        </p>
        <ol class="chamfer relative flex flex-col divide-y divide-line border border-line bg-surface">
          <li
            v-for="(id, i) in order"
            :key="id"
            class="flex flex-wrap items-center gap-3 px-4 py-2 text-sm"
            :class="[i >= size ? 'text-faint' : '', i === size ? 'border-t-2 border-t-line-strong' : '']"
          >
            <span class="tnum w-6 text-muted">{{ i < size ? i + 1 : '–' }}</span>
            <span class="min-w-32 flex-1">{{ nameOf(id) }}</span>
            <span v-if="rowOf(id)" class="tnum text-xs text-muted">{{ rowOf(id)!.wins }}–{{ rowOf(id)!.losses }} · {{ rowOf(id)!.win_pct }}%</span>
            <UiBadge v-if="rowOf(id)?.needs_admin_decision" variant="accent">Tied: admin decides</UiBadge>
            <span class="flex gap-1">
              <UiButton size="sm" variant="ghost" :disabled="i === 0" @click="move(i, -1)">↑<span class="sr-only"> Move {{ nameOf(id) }} up</span></UiButton>
              <UiButton size="sm" variant="ghost" :disabled="i === order.length - 1" @click="move(i, 1)">↓<span class="sr-only"> Move {{ nameOf(id) }} down</span></UiButton>
            </span>
          </li>
        </ol>
        <span class="flex flex-wrap gap-2">
          <UiButton variant="accent" :loading="setup.busy.value" :disabled="!changedFromSaved" @click="saveSeeds">Save the new seeds</UiButton>
          <UiButton variant="ghost" @click="replacing = false">Cancel</UiButton>
        </span>
        <PublicLogNotice />
      </section>

      <UiEmptyState
        v-else-if="order.length < 4"
        title="Not enough teams for the playoffs"
        :description="`The playoffs need at least 4 approved teams; ${divisionName ?? 'this season'} has ${order.length}.`"
      />

      <!-- Waiting for the regular season -->
      <section v-else aria-labelledby="po-waiting" class="flex flex-col gap-3">
        <h3 id="po-waiting" class="font-heading text-xl">Waiting for the regular season</h3>
        <p class="card-accent border border-line bg-surface-2 px-4 py-3 text-sm">
          <template v-if="regularLeft">
            <span class="tnum font-semibold">{{ regularLeft }}</span> regular-season {{ regularLeft === 1 ? 'match still needs' : 'matches still need' }}
            a result (a score, a forfeit or canceled). The bracket is made automatically when the last one is settled.
          </template>
          <template v-else>Every regular-season match is settled; the bracket is being made.</template>
        </p>
        <h4 class="eyebrow-line text-muted">Projected seeds (the standings right now)</h4>
        <p v-if="size < 8" class="text-sm text-muted">With {{ size }} teams, seeds 1{{ size < 7 ? ` to ${8 - size}` : '' }} {{ size < 7 ? 'start' : 'starts' }} in the semifinals.</p>
        <ol class="chamfer relative flex flex-col divide-y divide-line border border-line bg-surface">
          <li
            v-for="(id, i) in order"
            :key="id"
            class="flex flex-wrap items-center gap-3 px-4 py-2 text-sm"
            :class="[i >= size ? 'text-faint' : '', i === size ? 'border-t-2 border-t-line-strong' : '']"
          >
            <span class="tnum w-6 text-muted">{{ i < size ? i + 1 : '–' }}</span>
            <span class="min-w-32 flex-1">{{ nameOf(id) }}</span>
            <span v-if="rowOf(id)" class="tnum text-xs text-muted">{{ rowOf(id)!.wins }}–{{ rowOf(id)!.losses }} · {{ rowOf(id)!.win_pct }}%</span>
            <UiBadge v-if="rowOf(id)?.needs_admin_decision" variant="accent">Tied: admin decides</UiBadge>
          </li>
        </ol>
      </section>
    </template>
  </div>
</template>
