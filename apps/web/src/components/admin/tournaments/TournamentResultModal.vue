<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import { formatText, parseScore, scoreKey, scoreOptions, type TournamentEntry, type TournamentMatch } from '@/lib/tournaments'

/** Staff settle, correct or clear one tournament match. */
const props = defineProps<{ match: TournamentMatch | null; entries: Map<string, TournamentEntry>; busy: boolean }>()
const emit = defineEmits<{ close: []; save: [result: { score?: [number, number]; forfeit?: string }, reason: string] }>()

const open = computed({ get: () => props.match !== null, set: (v) => !v && emit('close') })
const home = computed(() => props.entries.get(props.match?.home_entry_id ?? '')?.name ?? 'Home')
const away = computed(() => props.entries.get(props.match?.away_entry_id ?? '')?.name ?? 'Away')
const pick = ref('')
const reason = ref('')
watch(() => props.match?.id, () => {
  const m = props.match
  pick.value = !m || m.status !== 'done' ? '' : m.forfeit ? `forfeit:${m.winner_entry_id === m.home_entry_id ? 'away' : 'home'}` : scoreKey([m.home_score!, m.away_score!])
  reason.value = ''
})
const options = computed(() => {
  const m = props.match
  if (!m) return []
  const canClear = m.status !== 'ready' || m.home_reported || m.away_reported
  return [
    ...scoreOptions(m, home.value, away.value),
    { value: 'forfeit:home', label: `${home.value} forfeits` },
    { value: 'forfeit:away', label: `${away.value} forfeits` },
    ...(canClear ? [{ value: 'clear', label: 'Clear the score, they play or report again' }] : []),
  ]
})
const reports = computed(() => {
  const m = props.match
  if (!m) return []
  return ([[home.value, m.home_report], [away.value, m.away_report]] as const).map(([name, r]) => ({ name, text: r ? `${home.value} ${r[0]}–${r[1]} ${away.value}` : 'Nothing yet' }))
})
function save() {
  const m = props.match
  if (!m || !pick.value || reason.value.trim().length < 3) return
  const score = parseScore(pick.value)
  const forfeit = pick.value === 'forfeit:home' ? m.home_entry_id : pick.value === 'forfeit:away' ? m.away_entry_id : null
  emit('save', score ? { score } : forfeit ? { forfeit } : {}, reason.value.trim())
}
</script>

<template>
  <UiModal v-model="open" :title="`${home} vs ${away}`" :description="match ? formatText(match.modes) : undefined">
    <form class="flex flex-col gap-4" @submit.prevent="save">
      <dl class="grid grid-cols-1 gap-2 border border-line bg-surface-2 p-3 text-sm sm:grid-cols-2">
        <div v-for="(r, i) in reports" :key="i"><dt class="eyebrow text-muted">{{ r.name }} sent</dt><dd class="mt-0.5">{{ r.text }}</dd></div>
      </dl>
      <UiSelect v-model="pick" label="Result" placeholder="Pick the result" :options="options" required />
      <UiInput v-model="reason" label="Reason" required hint="Everyone can see it. 3 to 300 characters." autocomplete="off" />
      <PublicLogNotice />
      <div class="flex justify-end gap-2">
        <UiButton variant="ghost" @click="open = false">Cancel</UiButton>
        <UiButton type="submit" :loading="busy" :disabled="!pick || reason.trim().length < 3">Save</UiButton>
      </div>
    </form>
  </UiModal>
</template>
