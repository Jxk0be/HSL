<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiInput from '@/components/ui/UiInput.vue'
import PublicLogNotice from './PublicLogNotice.vue'
import { loadModeOrder, useGameData } from '@/composables/useGameData'
import { adminResults, loadMatchOutcome, loadResultMaps, type MatchOutcomeFacts, type ResultMap } from '@/composables/useAdmin'
import { loadVeto } from '@/composables/useVeto'
import { outcomeLine } from '@/lib/matchOutcomeText'
import { useToast } from '@/composables/useToast'
import { parseStat, seriesState, slotModes, winsNeeded } from '@/lib/reporting'
import type { LineupMap } from '@/lib/veto'

/**
 * Override a match's result: set its maps and series directly. Player stats on kept maps stay.
 * A reason is required; it goes in the public audit log with the old and new scores.
 */
const props = defineProps<{
  match: { id: string; home: { tag: string; name: string }; away: { tag: string; name: string } } | null
}>()
const open = defineModel<boolean>({ default: false })
const emit = defineEmits<{ saved: [] }>()

const toast = useToast()
const game = useGameData()
const rows = ref<ResultMap[]>([])
const busy = ref(false)
const reason = ref('')
/** 3, or 5 for the playoff final (read from the match when the editor opens). */
const bestOf = ref(3)
/** The current result, said in words at the top (a forfeit has no maps, so the rows start empty). */
const facts = ref<MatchOutcomeFacts | null>(null)
const current = computed(() =>
  facts.value && props.match ? outcomeLine({ ...facts.value, home: props.match.home.tag, away: props.match.away.tag }) : null,
)
const isForfeit = computed(() => facts.value?.status === 'forfeit')
/** A forfeit shows only its result; the map inputs appear once staff say the match was played. */
const replacingForfeit = ref(false)
const showMaps = computed(() => !isForfeit.value || replacingForfeit.value)

/**
 * The dialog itself only opens once everything the form needs (maps, the current result, modes and
 * maps) has loaded, so it appears complete: no placeholder, no fade between states, no resizing.
 * `open` is the caller's request; `visible` is what the dialog shows.
 */
const visible = ref(false)
watch(visible, (v) => {
  if (!v) open.value = false
})

/** After saving: offer the stat sheet straight away (owner, Dec 8, 2026). */
const saved = ref(false)

/** New rows start with the map veto's maps when there was one. */
const lineup = ref<LineupMap[]>([])
const nextRow = (): ResultMap => {
  const v = lineup.value.find((l) => l.number === rows.value.length + 1)
  return { mode_id: v?.modeId ?? '', map_id: v?.mapId ?? '', home_score: null, away_score: null }
}

watch(open, async (v) => {
  if (!v || !props.match) {
    visible.value = false
    return
  }
  reason.value = ''
  saved.value = false
  replacingForfeit.value = false
  const [maps, f, order, veto] = await Promise.all([loadResultMaps(props.match.id), loadMatchOutcome(props.match.id), loadModeOrder(props.match.id), loadVeto(props.match.id), game.load()])
  modeOrder.value = order
  facts.value = f
  bestOf.value = f?.bestOf ?? 3
  rows.value = maps
  lineup.value = veto?.lineup ?? []
  while (rows.value.length < winsNeeded(bestOf.value)) rows.value.push(nextRow())
  if (open.value) visible.value = true
})

// Map numbers with a fixed mode always use it (the match's own order: playoff rounds differ).
const modeOrder = ref<(number | null)[] | null>(null)
const fixed = computed(() => slotModes(game.modes.value, bestOf.value, modeOrder.value))
watch([fixed, () => rows.value.length], () => {
  rows.value.forEach((r, i) => {
    const slot = fixed.value[i]
    if (slot && r.mode_id !== slot.id) {
      if (r.map_id && !game.legal.value.has(`${r.map_id}:${slot.id}`)) r.map_id = ''
      r.mode_id = slot.id
    }
  })
})

const series = computed(() => seriesState(rows.value.map((r) => ({ homeScore: r.home_score, awayScore: r.away_score })), bestOf.value))
const mapsFor = (modeId: string) => game.maps.value.filter((m) => !modeId || game.legal.value.has(`${m.id}:${modeId}`))

function setScore(i: number, side: 'home_score' | 'away_score', raw: string) {
  const v = parseStat(raw)
  const row = rows.value[i]
  if (row && v !== undefined) row[side] = v
}

async function save() {
  if (!props.match || !reason.value.trim()) return
  busy.value = true
  const r = await adminResults.setResult(props.match.id, rows.value, reason.value.trim())
  busy.value = false
  if (!r.ok) {
    toast.error(r.message)
    return
  }
  toast.success('Result overridden. Standings are recalculated.')
  saved.value = true
  emit('saved')
}
</script>

<template>
  <UiModal v-model="visible" :title="match ? `Override result: ${match.home.tag} vs ${match.away.tag}` : 'Override result'" size="lg">
    <div v-if="match && saved" class="flex flex-col gap-4">
      <p class="text-sm">
        Scores saved for <strong>{{ match.home.tag }} vs {{ match.away.tag }}</strong>. Standings are updated.
      </p>
      <p class="text-sm text-muted">Enter each player's kills and deaths now, while you have the scoreboards in front of you.</p>
      <div class="flex flex-wrap justify-end gap-2">
        <UiButton variant="ghost" @click="open = false">Done</UiButton>
        <UiButton variant="accent" :to="`/caster/matches/${match.id}`" @click="open = false">Enter player stats</UiButton>
      </div>
    </div>
    <form v-else-if="match" class="flex flex-col gap-4" @submit.prevent="save">
      <div v-if="current" class="border border-line-strong bg-surface-2 px-4 py-3 text-sm">
        <p><span class="text-muted">Right now:</span> <strong class="tnum">{{ current }}</strong></p>
        <p v-if="isForfeit && !replacingForfeit" class="mt-1 text-xs text-muted">No maps were played, so there are no scores to edit.</p>
        <p v-else-if="isForfeit" class="mt-1 text-xs text-muted">
          Saving replaces the forfeit with these scores and takes the forfeit off the team's count.
        </p>
      </div>
      <div v-if="!showMaps" class="flex flex-col gap-3">
        <p class="text-sm text-muted">
          If the forfeit was a mistake and the match was actually played, enter the real map scores instead. To change who forfeited,
          use <strong class="text-text">Record a forfeit</strong>.
        </p>
        <div class="flex justify-end gap-2">
          <UiButton variant="ghost" @click="open = false">Close</UiButton>
          <UiButton variant="secondary" @click="replacingForfeit = true">It was played: enter the map scores</UiButton>
        </div>
      </div>
      <template v-else>
      <p class="text-sm text-muted">
        Enter every map in order. This replaces the current result and settles any open map mismatches.
        Player stats on maps that stay are kept.
      </p>
      <div v-for="(r, i) in rows" :key="i" class="grid grid-cols-2 gap-2 border border-line p-3 sm:grid-cols-[auto_1fr_1fr_5rem_5rem]">
        <span class="col-span-2 self-center font-heading text-sm text-muted sm:col-span-1">Map {{ i + 1 }}</span>
        <label class="flex flex-col gap-1 text-xs">
          <span class="text-muted">Mode</span>
          <span v-if="fixed[i]" class="flex h-9 items-center border border-line bg-surface-2 px-2 text-sm font-semibold">{{ fixed[i]!.name }}</span>
          <select v-else v-model="r.mode_id" class="h-9 border border-line-strong bg-surface-2 px-2 text-sm focus-visible:outline-2 focus-visible:outline-accent">
            <option value="">Mode…</option>
            <option v-for="m in game.modes.value" :key="m.id" :value="m.id">{{ m.name }}</option>
          </select>
        </label>
        <label class="flex flex-col gap-1 text-xs">
          <span class="text-muted">Map</span>
          <select v-model="r.map_id" class="h-9 border border-line-strong bg-surface-2 px-2 text-sm focus-visible:outline-2 focus-visible:outline-accent">
            <option value="">Map…</option>
            <option v-for="m in mapsFor(r.mode_id)" :key="m.id" :value="m.id">{{ m.name }}</option>
          </select>
        </label>
        <label class="flex flex-col gap-1 text-xs">
          <span class="text-muted">{{ match.home.tag }}</span>
          <input :value="r.home_score ?? ''" inputmode="numeric" class="tnum h-9 border border-line-strong bg-surface-2 px-2 text-sm focus-visible:outline-2 focus-visible:outline-accent" @input="setScore(i, 'home_score', ($event.target as HTMLInputElement).value)" />
        </label>
        <label class="flex flex-col gap-1 text-xs">
          <span class="text-muted">{{ match.away.tag }}</span>
          <input :value="r.away_score ?? ''" inputmode="numeric" class="tnum h-9 border border-line-strong bg-surface-2 px-2 text-sm focus-visible:outline-2 focus-visible:outline-accent" @input="setScore(i, 'away_score', ($event.target as HTMLInputElement).value)" />
        </label>
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <UiButton size="sm" variant="secondary" :disabled="rows.length >= bestOf" @click="rows.push(nextRow())">Add map</UiButton>
        <UiButton size="sm" variant="ghost" :disabled="rows.length <= winsNeeded(bestOf)" @click="rows.pop()">Remove last map</UiButton>
        <span class="tnum ml-auto text-sm">Series {{ match.home.tag }} {{ series.home }} – {{ series.away }} {{ match.away.tag }}</span>
      </div>
      <UiInput
        v-model="reason"
        label="Reason (shown in the public audit log)"
        placeholder="e.g. Scoreboard screenshot shows 250–243, not 250–234"
        hint="Required, up to 500 characters. The log also shows the old and new scores."
        required
      />
      <PublicLogNotice />
      <div class="flex justify-end gap-2">
        <UiButton variant="ghost" @click="open = false">Cancel</UiButton>
        <UiButton type="submit" :loading="busy" :disabled="!reason.trim()">Override result</UiButton>
      </div>
      </template>
    </form>
  </UiModal>
</template>
