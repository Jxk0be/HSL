<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiInput from '@/components/ui/UiInput.vue'
import PublicLogNotice from './PublicLogNotice.vue'
import { useGameData } from '@/composables/useGameData'
import { adminResults, loadMatchBestOf, loadResultMaps, type ResultMap } from '@/composables/useAdmin'
import { useToast } from '@/composables/useToast'
import { parseStat, seriesState, slotModes, winsNeeded } from '@/lib/reporting'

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
/** 3, or 5 for the playoff grand final and its reset (read from the match when the editor opens). */
const bestOf = ref(3)

const blank = (): ResultMap => ({ mode_id: '', map_id: '', home_score: null, away_score: null })

watch(open, async (v) => {
  if (!v || !props.match) return
  reason.value = ''
  void game.load()
  const [maps, len] = await Promise.all([loadResultMaps(props.match.id), loadMatchBestOf(props.match.id)])
  bestOf.value = len
  rows.value = maps
  while (rows.value.length < winsNeeded(bestOf.value)) rows.value.push(blank())
})

// Map numbers with a fixed mode (series_slot) always use it.
const fixed = computed(() => slotModes(game.modes.value, bestOf.value))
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
  open.value = false
  emit('saved')
}
</script>

<template>
  <UiModal v-model="open" :title="match ? `Override result: ${match.home.tag} vs ${match.away.tag}` : 'Override result'" size="lg">
    <form v-if="match" class="flex flex-col gap-4" @submit.prevent="save">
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
        <UiButton size="sm" variant="secondary" :disabled="rows.length >= bestOf" @click="rows.push(blank())">Add map</UiButton>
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
    </form>
  </UiModal>
</template>
