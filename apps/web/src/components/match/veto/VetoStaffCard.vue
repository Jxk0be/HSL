<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCard from '@/components/ui/UiCard.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import { useGameData } from '@/composables/useGameData'
import { useToast } from '@/composables/useToast'
import type { useMatchVeto } from '@/composables/useVeto'
import { formatLeagueTime } from '@/lib/time'
import { playedText, turnTeamId, turnText, type Veto, type VetoTurn } from '@/lib/veto'

/** Staff controls for one match's veto. Every action needs a reason and is publicly logged. */
const props = defineProps<{
  source: ReturnType<typeof useMatchVeto>
  home: { id: string; tag: string }
  away: { id: string; tag: string }
  /** The veto opens with the match time, days ahead. */
  early?: boolean
}>()
const toast = useToast()
const game = useGameData()
const veto = computed<Veto | null>(() => props.source.veto.value)
const tag = (id: string | null) => (id === props.home.id ? props.home.tag : id === props.away.id ? props.away.tag : 'Team')

/** Why it can't start (a setup problem, or it's over), shown instead of the Start button. */
const problem = ref<string | null>(null)
watch(() => veto.value === null, async (none) => { problem.value = none ? await props.source.problem() : null }, { immediate: true })

type Action = 'start' | 'pause' | 'resume' | 'reset' | 'override' | 'complete'
const TEXT: Record<Action, { title: string; description: string; button: string; done: string }> = {
  start: { title: 'Start the veto', description: 'It starts now, even if a team hasn’t checked in. Both teams get their turns.', button: 'Start the veto', done: 'Veto started' },
  pause: { title: 'Pause the veto', description: 'The clock stops until you resume.', button: 'Pause', done: 'Veto paused' },
  resume: { title: 'Resume the veto', description: 'The turn goes on with the time it had left (at least 15 seconds).', button: 'Resume', done: 'Veto resumed' },
  reset: { title: 'Start the veto over', description: 'Every choice is thrown away and a new veto starts now.', button: 'Start over', done: 'Veto started over' },
  override: { title: 'Change a map or side', description: 'Use this when a choice was wrong or something else was played. Reports already sent follow the change.', button: 'Save the change', done: 'Veto changed' },
  complete: { title: 'Finish the veto for the teams', description: 'Enter the choices you know. Anything left empty is chosen at random.', button: 'Finish the veto', done: 'Veto finished' },
}
const EARLY_TEXT: Partial<Record<Action, string>> = {
  start: 'Both teams get their turns. In the last hour before the match, every turn has a short clock.',
  pause: 'Neither team’s turn time counts until you resume.',
  resume: 'The teams get the paused time back before the cutoff, but never later than 30 minutes before the match.',
  reset: 'Every choice is thrown away and a new veto starts now. In the last hour before the match, every turn has a short clock.',
}
const description = computed(() => (props.early && EARLY_TEXT[action.value]) || TEXT[action.value].description)
const action = ref<Action>('start')
const open = ref(false)
const reason = ref('')
const error = ref('')
const position = ref<string>('')
const choice = ref<string>('')
const choices = ref<Record<string, string>>({})

function show(a: Action) {
  action.value = a
  reason.value = error.value = position.value = choice.value = ''
  choices.value = {}
  open.value = true
  if (a === 'override') void game.load()
}
watch(position, () => (choice.value = ''))

const changeable = computed(() =>
  (veto.value?.played ?? []).filter((p) => p.action !== 'choose' && p.action !== 'control').map((p) => ({ value: String(p.position), label: p.teamId ? `${tag(p.teamId)} ${playedText(p)}` : playedText(p) })),
)
const SIDES = [{ value: '1', label: 'Team 1' }, { value: '2', label: 'Team 2' }]
const newChoices = computed(() => {
  const p = veto.value?.played.find((x) => String(x.position) === position.value)
  if (!p) return []
  if (p.action === 'side') return SIDES.filter((s) => s.value !== p.value)
  const taken = new Set(veto.value!.played.filter((x) => x.modeId === p.modeId && (x.action === 'pick' || x.action === 'last')).map((x) => x.mapId))
  return game.maps.value
    .filter((m) => game.legal.value.has(`${m.id}:${p.modeId}`) && m.id !== p.mapId && !taken.has(m.id))
    .map((m) => ({ value: m.id, label: m.name }))
})
const remaining = computed(() => {
  const v = veto.value
  if (!v || v.status !== 'running') return []
  const turns: { position: number; turn: VetoTurn | null }[] = []
  for (let i = v.position; i <= v.turns.length; i++) turns.push({ position: i, turn: i === 0 ? null : v.turns[i - 1]! })
  // A mode's last map isn't chosen by anyone.
  return turns.filter((t) => t.turn?.action !== 'last').map(({ position: n, turn }) => ({
    key: String(n),
    label: `${turnTeamId(v, n) ? tag(turnTeamId(v, n)) : `Team ${turn?.team}`}: ${turnText(turn, v.lineup)}`,
    options: !turn
      ? [{ value: 'A', label: 'Team A' }, { value: 'B', label: 'Team B' }]
      : turn.action === 'side'
        ? SIDES
        : v.pool.filter((p) => p.modeId === turn.modeId && !v.played.some((x) => x.modeId === p.modeId && x.mapId === p.mapId)).map((p) => ({ value: p.mapId, label: p.map })),
  }))
})

async function submit() {
  if (!reason.value.trim()) return void (error.value = 'Give a reason. It goes in the public audit log.')
  if (action.value === 'override' && (!position.value || !choice.value)) return void (error.value = 'Choose what to change and the new choice.')
  const payload =
    action.value === 'override' ? { position: Number(position.value), choice: choice.value } : action.value === 'complete' ? { choices: choices.value } : {}
  const r = await props.source.staff(action.value, reason.value.trim(), payload)
  if (!r.ok) return void (error.value = r.message)
  open.value = false
  toast.success(TEXT[action.value].done)
}
</script>

<template>
  <UiCard accent="neutral" eyebrow="Staff only" title="Map veto">
    <template v-if="!veto">
      <p class="text-sm text-muted">
        {{ problem ? `No veto: ${problem}.` : early ? 'It opens by itself within a minute of the match getting its time.' : 'It starts by itself once both teams check in, or at match time. Later playoff rounds wait for both check-ins or for you.' }}
      </p>
      <UiButton v-if="!problem" class="mt-4" size="sm" variant="secondary" @click="show('start')">Start the veto now</UiButton>
    </template>
    <p v-if="veto?.early && veto.status === 'running' && !veto.paused" class="mb-4 text-sm text-muted">
      {{ veto.early.controlTeamId ? `${tag(veto.early.controlTeamId)} chooses the rest. Random from` : 'Has to be finished by' }}
      {{ formatLeagueTime(veto.early.controlTeamId ? veto.early.randomAt : veto.early.cutoffAt) }}.
    </p>
    <div v-if="veto" class="flex flex-wrap gap-2">
      <template v-if="veto.status === 'running'">
        <UiButton v-if="veto.paused" size="sm" @click="show('resume')">Resume</UiButton>
        <UiButton v-else size="sm" variant="secondary" @click="show('pause')">Pause</UiButton>
        <UiButton size="sm" variant="secondary" @click="show('complete')">Finish for the teams</UiButton>
      </template>
      <UiButton v-if="changeable.length" size="sm" variant="secondary" @click="show('override')">Change a map or side</UiButton>
      <UiButton size="sm" variant="danger" @click="show('reset')">Start over</UiButton>
    </div>

    <UiModal v-model="open" :title="TEXT[action].title" :description="description">
      <form class="flex flex-col gap-4" @submit.prevent="submit">
        <template v-if="action === 'override'">
          <UiSelect v-model="position" label="Change" placeholder="Choose a turn" :options="changeable" required />
          <UiSelect v-model="choice" label="To" placeholder="Choose" :options="newChoices" :disabled="!position" required />
        </template>
        <template v-if="action === 'complete'">
          <UiSelect
            v-for="r in remaining"
            :key="r.key"
            :model-value="choices[r.key] ?? ''"
            :label="r.label"
            :options="[{ value: '', label: 'Random' }, ...r.options]"
            @update:model-value="choices = { ...choices, [r.key]: String($event) }"
          />
        </template>
        <label class="flex flex-col gap-1.5 text-sm">
          <span class="eyebrow text-muted">Reason *</span>
          <textarea v-model="reason" rows="2" maxlength="500" class="border border-line-strong bg-surface-2 px-3 py-2" />
        </label>
        <p v-if="error" class="text-sm text-loss" role="alert">{{ error }}</p>
        <PublicLogNotice />
        <div class="flex justify-end gap-2">
          <UiButton variant="ghost" @click="open = false">Cancel</UiButton>
          <UiButton type="submit" :variant="action === 'reset' ? 'danger' : 'primary'" :loading="source.busy.value">{{ TEXT[action].button }}</UiButton>
        </div>
      </form>
    </UiModal>
  </UiCard>
</template>
