<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import TournamentFormatField from './TournamentFormatField.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiDateTimePicker from '@/components/ui/UiDateTimePicker.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import { site } from '@/config/site'
import { useToast } from '@/composables/useToast'
import { loadModeRotation, saveTournament } from '@/composables/useTournaments'
import { LEAGUE_TZ } from '@/lib/time'
import { allModes, type Tournament } from '@/lib/tournaments'
import { RANK_OPTIONS } from '@/lib/validation/profile'

/** Create or edit a tournament. Once teams have registered, size and ranks are fixed; once the bracket is made, only the text, entry and prize change. */
const props = defineProps<{ tournament?: Tournament | null; hasTeams?: boolean }>()
const open = defineModel<boolean>({ default: false })
const emit = defineEmits<{ saved: [id: string] }>()
const toast = useToast()

/** The active modes in series order; empty until they're loaded. */
const rotation = ref<string[]>([])
const modesFailed = ref(false)
const blank = () => ({
  name: '', description: '', starts: null as Date | null, closes: null as Date | null,
  max_teams: 16, team_size: 4, max_subs: 2, min_rank: '', max_rank: '',
  modes: allModes(rotation.value, 3), semifinal_modes: allModes(rotation.value, 3), final_modes: allModes(rotation.value, 5),
  entry_fee: '', prize_pool: '',
})
const form = ref(blank())
const saving = ref(false)
watch(open, async (o) => {
  if (!o) return
  rotation.value = []
  const loaded = await loadModeRotation()
  modesFailed.value = !loaded
  rotation.value = loaded ?? []
  const t = props.tournament
  form.value = t
    ? {
        name: t.name, description: t.description ?? '', starts: new Date(t.starts_at), closes: new Date(t.registration_closes_at),
        max_teams: t.max_teams, team_size: t.team_size, max_subs: t.max_subs, min_rank: t.min_rank ?? '', max_rank: t.max_rank ?? '',
        modes: [...t.modes], semifinal_modes: [...t.semifinal_modes], final_modes: [...t.final_modes],
        entry_fee: t.entry_fee ?? '', prize_pool: t.prize_pool ?? '',
      }
    : blank()
})

const textOnly = computed(() => props.tournament?.status === 'live' || props.tournament?.status === 'complete')
const numbers = (list: number[], label: (n: number) => string) => list.map((n) => ({ value: n, label: label(n) }))
const teamCounts = numbers([4, 8, 16, 32, 64], (n) => `${n} teams`)
const sizes = numbers([1, 2, 3, 4], (n) => `${n}v${n}`)
const subCounts = numbers([0, 1, 2, 3], (n) => (n ? `Up to ${n}` : 'None'))
const ranks = computed(() => (label: string) => [{ value: '', label }, ...RANK_OPTIONS])
const problem = computed(() => {
  const f = form.value
  if (f.name.trim().length < 3) return 'Give it a name.'
  if (!f.starts || !f.closes) return 'Pick when registration closes and when it starts.'
  if (f.closes > f.starts) return 'Registration has to close before the start.'
  if (f.entry_fee.trim().length > 100 || f.prize_pool.trim().length > 100) return 'Entry and prize pool are at most 100 characters each.'
  return null
})
const now = new Date()

async function save() {
  const f = form.value
  if (problem.value || !f.starts || !f.closes) return
  saving.value = true
  const { starts, closes, ...rest } = f
  const r = await saveTournament(props.tournament?.id ?? null, { ...rest, starts_at: starts.toISOString(), registration_closes_at: closes.toISOString() })
  saving.value = false
  if (!r.ok) return void toast.error(r.message)
  toast.success(props.tournament ? 'Saved.' : 'Draft saved. Only Staff can see it until you open registration.')
  open.value = false
  emit('saved', r.id!)
}
</script>

<template>
  <UiModal v-model="open" variant="drawer" size="lg" :title="tournament ? 'Edit tournament' : 'New tournament'">
    <p v-if="modesFailed" class="text-sm" role="alert">The game modes didn't load. Close this and try again. Modes are set on Season → Modes & maps.</p>
    <UiLoader v-else-if="!rotation.length" size="panel" />
    <form v-else class="flex flex-col gap-6" @submit.prevent="save">
      <UiInput v-model="form.name" label="Name" required placeholder="Winter Cup" autocomplete="off" />
      <label class="flex flex-col gap-1.5">
        <span class="eyebrow text-muted">Details</span>
        <textarea v-model="form.description" rows="5" maxlength="4000" class="border border-line-strong bg-surface-2 px-3 py-2 text-sm focus-visible:outline-2 focus-visible:outline-accent" />
        <span class="text-xs text-muted">Rules, map picks, where to find opponents. Shown on the tournament page.</span>
      </label>
      <div class="grid grid-cols-1 gap-4 sm:grid-cols-2">
        <UiInput v-model="form.entry_fee" label="Entry" placeholder="$10 per team" hint="Leave empty if it's free." autocomplete="off" />
        <UiInput v-model="form.prize_pool" label="Prize pool" placeholder="$200 to the winners" hint="Leave empty if there's none." autocomplete="off" />
        <p class="-mt-2 text-xs text-muted sm:col-span-2">Text only: the site doesn't collect or pay anything. The page tells players: “{{ site.tournamentMoney }}”</p>
      </div>
      <template v-if="!textOnly">
        <div class="grid grid-cols-1 gap-4 sm:grid-cols-3">
          <UiSelect v-model="form.max_teams" label="Most teams" :options="teamCounts" />
          <UiSelect v-model="form.team_size" label="Team size" :options="sizes" :disabled="hasTeams" />
          <UiSelect v-model="form.max_subs" label="Subs" :options="subCounts" :disabled="hasTeams" />
        </div>
        <div class="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <UiSelect v-model="form.min_rank" label="Lowest rank" :options="ranks('No limit')" :disabled="hasTeams" />
          <UiSelect v-model="form.max_rank" label="Highest rank" :options="ranks('No limit')" :disabled="hasTeams" />
        </div>
        <p v-if="hasTeams" class="-mt-3 text-xs text-muted">Teams have registered, so team size, subs and ranks can't change.</p>
        <div class="flex flex-col gap-4">
          <TournamentFormatField v-if="form.max_teams > 4" v-model="form.modes" label="Early rounds" :rotation="rotation" />
          <TournamentFormatField v-model="form.semifinal_modes" label="Semifinals" :rotation="rotation" />
          <TournamentFormatField v-model="form.final_modes" label="Final" :rotation="rotation" />
        </div>
        <UiDateTimePicker v-model="form.starts" label="Starts" :min="now" :tz="LEAGUE_TZ" />
        <UiDateTimePicker v-model="form.closes" label="Registration closes" :min="now" :max="form.starts" :tz="LEAGUE_TZ" />
      </template>
      <PublicLogNotice v-if="tournament && tournament.status !== 'draft'" />
      <div class="flex flex-wrap items-center justify-end gap-3">
        <p v-if="problem" class="mr-auto text-sm text-muted">{{ problem }}</p>
        <UiButton variant="ghost" @click="open = false">Cancel</UiButton>
        <UiButton type="submit" :loading="saving" :disabled="Boolean(problem)">{{ tournament ? 'Save' : 'Save draft' }}</UiButton>
      </div>
    </form>
  </UiModal>
</template>
