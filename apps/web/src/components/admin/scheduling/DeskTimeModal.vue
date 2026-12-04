<script setup lang="ts">
import { computed, ref, useId, watch } from 'vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiButton from '@/components/ui/UiButton.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import { formatLeagueTime, formatLocalTime, localTimeZone, toZoned, zonedToUtc } from '@/lib/time'
import type { DeskRow } from '@/lib/schedulingDesk'

/**
 * Set a match's time or extend its deadline (Admin → Scheduling). The picker is in Eastern
 * (league time); the viewer's own time is shown alongside. The database re-checks everything.
 */
const props = defineProps<{
  match: DeskRow | null
  mode: 'time' | 'deadline'
  submit: (at: string, reason: string) => Promise<{ ok: boolean; message?: string }>
}>()
const open = defineModel<boolean>({ default: false })

const id = useId()
const value = ref('')
const reason = ref('')
const error = ref<string | null>(null)
const busy = ref(false)

const toEtInput = (iso: string) => {
  const z = toZoned(iso)
  return `${z.date}T${z.time}`
}

watch(open, (v) => {
  if (!v || !props.match) return
  const m = props.match
  const start = props.mode === 'deadline' ? (m.playBy ?? m.scheduledAt) : m.timeTbd && m.pending ? m.pending.proposedAt : m.scheduledAt
  value.value = toEtInput(start)
  reason.value = ''
  error.value = null
})

const picked = computed(() => {
  const [date, time] = value.value.split('T')
  return date && time ? zonedToUtc(date, time) : null
})
const localTz = localTimeZone()
const sameZone = computed(() => localTz === 'America/New_York')

const problem = computed(() => {
  const m = props.match
  const at = picked.value
  if (!m || !at) return 'Pick a date and time.'
  if (props.mode === 'time') {
    if (at.getTime() <= Date.now()) return 'That time has already passed.'
    if (m.playBy && at.getTime() > new Date(m.playBy).getTime())
      return `That's after the deadline (${formatLeagueTime(m.playBy)}). Extend the deadline first.`
  } else {
    if (at.getTime() < Date.now() + 3_600_000) return 'The new deadline has to be at least an hour from now.'
    if (m.playBy && at.getTime() <= new Date(m.playBy).getTime()) return 'The new deadline has to be later than the current one.'
  }
  return null
})

async function onSubmit() {
  if (problem.value || !picked.value) {
    error.value = problem.value
    return
  }
  if (!reason.value.trim()) {
    error.value = 'Give a reason. It goes in the public audit log and the Discord post.'
    return
  }
  busy.value = true
  const r = await props.submit(picked.value.toISOString(), reason.value.trim())
  busy.value = false
  if (!r.ok) {
    error.value = r.message ?? 'Something went wrong.'
    return
  }
  open.value = false
}

const title = computed(() => (props.mode === 'time' ? 'Set match time' : 'Extend deadline'))
const description = computed(() =>
  props.match ? `${props.match.home.name} vs ${props.match.away.name}` : undefined,
)
</script>

<template>
  <UiModal v-model="open" :title="title" :description="description" size="sm">
    <form v-if="match" class="flex flex-col gap-4" @submit.prevent="onSubmit">
      <p v-if="mode === 'time'" class="text-sm text-muted">
        Sets the agreed time for both teams. Any pending proposal or reschedule request is closed, and the bot posts the
        new time in the matchup channel and both team channels.
      </p>
      <p v-else class="text-sm text-muted">
        Gives the teams more time to agree. The match stays without a time; proposals made from now on count for the new
        deadline.
        <template v-if="match.playBy"> Current deadline: <strong class="text-text">{{ formatLeagueTime(match.playBy) }}</strong>.</template>
      </p>

      <div class="flex flex-col gap-1.5">
        <label :for="`${id}-at`" class="eyebrow text-muted">{{ mode === 'time' ? 'Start time' : 'New deadline' }} (Eastern)</label>
        <input
          :id="`${id}-at`"
          v-model="value"
          type="datetime-local"
          required
          :aria-describedby="`${id}-local`"
          class="h-11 w-full border border-line-strong bg-surface-2 px-3 text-sm text-text [color-scheme:dark] focus:border-accent focus:outline-none focus-visible:outline-2 focus-visible:outline-offset-1"
        />
        <p :id="`${id}-local`" class="text-xs text-muted">
          <template v-if="picked">
            {{ formatLeagueTime(picked.toISOString()) }}<template v-if="!sameZone"> · your time: {{ formatLocalTime(picked.toISOString()) }} ({{ localTz }})</template>
          </template>
          <template v-else>League time is Eastern (America/New_York).</template>
        </p>
      </div>

      <div class="flex flex-col gap-1.5">
        <label :for="`${id}-reason`" class="eyebrow text-muted">Reason <span class="text-text" aria-hidden="true">*</span></label>
        <textarea
          :id="`${id}-reason`"
          v-model="reason"
          rows="3"
          maxlength="500"
          required
          placeholder="e.g. Both captains agreed in the ticket"
          class="border border-line-strong bg-surface-2 px-3 py-2 text-sm focus:border-accent focus:outline-none focus-visible:outline-2 focus-visible:outline-accent"
        />
      </div>

      <p v-if="error" role="alert" class="text-sm text-loss">{{ error }}</p>
      <PublicLogNotice />
      <div class="flex flex-wrap justify-end gap-2">
        <UiButton variant="ghost" @click="open = false">Cancel</UiButton>
        <UiButton type="submit" :loading="busy">{{ mode === 'time' ? 'Set time' : 'Extend deadline' }}</UiButton>
      </div>
    </form>
  </UiModal>
</template>
