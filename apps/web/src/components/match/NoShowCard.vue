<script setup lang="ts">
import { computed, ref } from 'vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCard from '@/components/ui/UiCard.vue'
import UiModal from '@/components/ui/UiModal.vue'
import LeagueTime from './LeagueTime.vue'
import { NO_SHOW_FROM, NO_SHOW_UNTIL, type NoShowState } from '@/lib/noShow'
import { winsNeeded } from '@/lib/reporting'

/**
 * A captain reports that the other team didn't show up (same report as the button in the matchup channel
 * and /noshow). Once reported, everyone sees it and Staff can overturn it with a public reason.
 */
const props = defineProps<{
  state: NoShowState
  match: { scheduledAt: string; bestOf: number; home: { id: string; name: string; tag: string }; away: { id: string; name: string; tag: string } }
  phase: 'soon' | 'open' | null
  /** The team the viewer captains. */
  captainOf: string | null
  staff?: boolean
  busy?: boolean
}>()
const emit = defineEmits<{
  report: [done: (error?: string) => void]
  overturn: [change: { reason: string; done: (error?: string) => void }]
}>()

const team = (id: string) => (id === props.match.home.id ? props.match.home : props.match.away)
const mine = computed(() => (props.captainOf ? team(props.captainOf) : null))
const other = computed(() => (props.captainOf === props.match.home.id ? props.match.away : props.match.home))
const report = computed(() => props.state.report)
const wins = computed(() => winsNeeded(props.match.bestOf))
const at = (ms: number) => new Date(Date.parse(props.match.scheduledAt) + ms).toISOString()

const open = ref<'report' | 'overturn' | null>(null)
const isOpen = computed({ get: () => open.value !== null, set: (v) => { if (!v) open.value = null } })
const reason = ref('')
const error = ref('')
function show(what: 'report' | 'overturn') {
  reason.value = error.value = ''
  open.value = what
}
const done = (message?: string) => {
  if (message) error.value = message
  else open.value = null
}
function submit() {
  error.value = ''
  if (open.value === 'report') return emit('report', done)
  if (!reason.value.trim()) return void (error.value = 'Give a reason. It goes in the public audit log and to both teams.')
  emit('overturn', { reason: reason.value.trim(), done })
}
</script>

<template>
  <UiCard id="no-show" class="scroll-mt-24" accent="neutral" :eyebrow="report ? 'No-show' : 'Captains only'" :title="report ? (report.overturned ? 'No-show overturned' : `${team(report.absentTeamId).name} didn’t show up`) : 'Is the other team missing?'">
    <div class="flex flex-col gap-4 text-sm">
      <template v-if="report">
        <p v-if="report.overturned" class="text-muted">
          {{ team(report.teamId).name }} reported {{ team(report.absentTeamId).name }} as a no-show. Staff overturned it, so it isn’t a forfeit.
          <strong class="text-text">Reason:</strong> {{ report.overturned.reason }}
        </p>
        <p v-else class="text-muted">
          {{ team(report.teamId).name }} reported the no-show <LeagueTime :iso="report.at" /> and wins {{ wins }}–0 by forfeit. Only Staff can overturn it.
        </p>
        <UiButton v-if="staff && report.stands" size="sm" variant="secondary" class="self-start" @click="show('overturn')">Overturn the no-show</UiButton>
      </template>
      <template v-else>
        <p v-if="phase === 'soon'" class="text-muted">
          If {{ other.name }} isn’t ready by <LeagueTime :iso="at(NO_SHOW_FROM)" />, you can report a no-show here. Your team needs 4 players checked in.
        </p>
        <template v-else>
          <p class="text-muted">
            {{ other.name }} isn’t ready? Report a no-show until <LeagueTime :iso="at(NO_SHOW_UNTIL)" />. They forfeit the series right away. If you’re already playing, ignore this.
          </p>
          <UiButton v-if="state.mayReport" size="sm" variant="danger" class="self-start" @click="show('report')">Report a no-show</UiButton>
          <p v-else-if="state.problem">{{ state.problem }}</p>
        </template>
      </template>
    </div>

    <UiModal v-model="isOpen" :title="open === 'overturn' ? 'Overturn the no-show' : `Report ${other.name} as a no-show?`">
      <form class="flex flex-col gap-4 text-sm" @submit.prevent="submit">
        <p v-if="open === 'report'" class="text-muted">
          <strong class="text-text">{{ other.name }}</strong> forfeits the series and <strong class="text-text">{{ mine?.name }}</strong> wins {{ wins }}–0, right away. It counts toward their
          2-forfeit limit. Both teams and Staff are told, and Staff can overturn it.
        </p>
        <template v-else>
          <p class="text-muted">
            The match goes back to how it was, with its check-ins, and the forfeit comes off the count. The same no-show can’t be reported again. Then the teams play, or you set a new time on the scheduling desk.
          </p>
          <label class="flex flex-col gap-1.5">
            <span class="eyebrow text-muted">Reason *</span>
            <textarea v-model="reason" rows="2" maxlength="500" class="border border-line-strong bg-surface-2 px-3 py-2" />
          </label>
          <PublicLogNotice />
        </template>
        <p v-if="error" class="text-loss" role="alert">{{ error }}</p>
        <div class="flex justify-end gap-2">
          <UiButton variant="ghost" @click="open = null">Cancel</UiButton>
          <UiButton type="submit" :variant="open === 'report' ? 'danger' : 'primary'" :loading="busy">{{ open === 'overturn' ? 'Overturn it' : 'They didn’t show up' }}</UiButton>
        </div>
      </form>
    </UiModal>
  </UiCard>
</template>
