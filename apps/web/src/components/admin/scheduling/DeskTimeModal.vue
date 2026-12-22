<script setup lang="ts">
import { computed, ref, useId, watch } from 'vue'
import UiCheckbox from '@/components/ui/UiCheckbox.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiDateTimePicker from '@/components/ui/UiDateTimePicker.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import { loadBothFree, loadMatchTimeHistory } from '@/composables/useSchedulingDesk'
import { NOTICE_MS } from '@/lib/matchTime'
import { formatLeagueTime, LEAGUE_TZ } from '@/lib/time'
import { agreeBy, deskBlock, deskWarnings, openSlots, pastDeadline, type DeskRow } from '@/lib/schedulingDesk'

/**
 * Set a match's time or extend its deadline (Admin → Scheduling). The picker is in Eastern
 * (league time); the viewer's own time is shown alongside. The database re-checks everything.
 * Matches with an "agree by" deadline (Season 2 on) also get the times the teams asked for, the week's
 * open slots, and a warning to confirm when a time overlaps another match or breaks a rule.
 */
const props = defineProps<{
  match: DeskRow | null
  mode: 'time' | 'deadline'
  /** The season's matches, to find open slots and overlaps. */
  rows?: readonly DeskRow[]
  submit: (at: string, reason: string, override: boolean) => Promise<{ ok: boolean; message?: string }>
}>()
const open = defineModel<boolean>({ default: false })

const id = useId()
const picked = ref<Date | null>(null)
/** Set when the modal opens, so the picker doesn't offer days that have passed. */
const min = ref<Date | null>(null)
const reason = ref('')
const error = ref<string | null>(null)
const busy = ref(false)
const override = ref(false)
/** The database found a problem this page didn't know about (a match set a moment ago): let Staff confirm it. */
const refused = ref(false)
/** Times the teams asked for: proposals first, then hours 4+ on each side marked as free. */
const wanted = ref<{ at: string; note: string }[]>([])
const rows = computed(() => props.rows ?? [])
const smart = computed(() => props.mode === 'time' && Boolean(props.match?.scheduleBy))
const slots = computed(() => (open.value && smart.value && props.match ? openSlots(props.match, rows.value) : []))
const warnings = computed(() => (smart.value && props.match && picked.value ? deskWarnings(props.match, rows.value, picked.value.getTime()) : []))
/** The wanted times that would work as they are. */
const suggestions = computed(() => {
  const m = props.match
  return m ? wanted.value.filter((w) => !deskBlock(m, rows.value, Date.parse(w.at)) && !deskWarnings(m, rows.value, Date.parse(w.at)).length).slice(0, 6) : []
})

async function loadWanted(m: DeskRow) {
  const [history, free] = await Promise.all([loadMatchTimeHistory(m.id), loadBothFree(m.id)])
  if (props.match?.id !== m.id) return
  const out = new Map<number, { at: string; note: string }>()
  for (const h of history.ok ? history.value : []) {
    if (h.kind === 'proposal' && !out.has(Date.parse(h.proposedAt))) out.set(Date.parse(h.proposedAt), { at: h.proposedAt, note: `${h.teamTag ?? 'A team'} proposed it` })
  }
  for (const s of free) {
    const count = `${m.home.tag} ${s.home}, ${m.away.tag} ${s.away} free`
    const had = out.get(Date.parse(s.at))
    out.set(Date.parse(s.at), { at: s.at, note: had ? `${had.note} · ${count}` : count })
  }
  wanted.value = [...out.values()]
}

const dayName = (day: string) => new Intl.DateTimeFormat('en-US', { weekday: 'short', month: 'short', day: 'numeric', timeZone: 'UTC' }).format(new Date(`${day}T00:00:00Z`))
const hourName = (d: Date) => new Intl.DateTimeFormat('en-US', { hour: 'numeric', timeZone: LEAGUE_TZ }).format(d)
const isPicked = (at: number) => picked.value?.getTime() === at

watch(open, (v) => {
  if (!v || !props.match) return
  const m = props.match
  const start = props.mode === 'deadline' ? (agreeBy(m) ?? m.scheduledAt) : m.timeTbd && m.pending ? m.pending.proposedAt : m.scheduledAt
  min.value = new Date(Date.now() + (props.mode === 'deadline' ? 3_600_000 : 0))
  // While no time is agreed, scheduledAt only holds the week's last start: nothing is picked for Staff.
  picked.value = smart.value && m.timeTbd && !m.pending ? null : new Date(start)
  reason.value = smart.value && pastDeadline(m) ? "The teams didn't agree on a time by the deadline." : ''
  wanted.value = []
  override.value = false
  refused.value = false
  if (smart.value) void loadWanted(m)
  error.value = null
})

watch(picked, () => {
  override.value = false
  refused.value = false
  error.value = null
})

const problem = computed(() => {
  const m = props.match
  const at = picked.value
  if (!m || !at) return 'Pick a date and time.'
  if (props.mode === 'time') {
    if (at.getTime() <= Date.now()) return 'That time has already passed.'
    const block = deskBlock(m, rows.value, at.getTime())
    if (block) return block
  } else {
    if (at.getTime() < Date.now() + 3_600_000) return 'The new deadline has to be at least an hour from now.'
    const current = agreeBy(m)
    if (current && at.getTime() <= Date.parse(current)) return 'The new deadline has to be later than the current one.'
    if (m.scheduleBy && m.playBy && at.getTime() > Date.parse(m.playBy) - NOTICE_MS) return `The match has to start by ${formatLeagueTime(m.playBy)} and a time needs 5 hours' notice. Pick an earlier deadline, or set the time yourself.`
  }
  return null
})

async function onSubmit() {
  if (problem.value || !picked.value) {
    error.value = problem.value
    return
  }
  if (warnings.value.length && !override.value) {
    error.value = 'Confirm the warning, or pick another time.'
    return
  }
  if (!reason.value.trim()) {
    error.value = 'Give a reason. It goes in the public audit log and the Discord post.'
    return
  }
  busy.value = true
  const r = await props.submit(picked.value.toISOString(), reason.value.trim(), override.value)
  busy.value = false
  if (!r.ok) {
    error.value = r.message ?? 'Something went wrong.'
    refused.value = smart.value && /Confirm it to set/.test(error.value)
    return
  }
  open.value = false
}

const title = computed(() => (props.mode === 'time' ? 'Set match time' : props.match?.scheduleBy ? 'More time to agree' : 'Extend deadline'))
const description = computed(() =>
  props.match ? `${props.match.home.name} vs ${props.match.away.name}` : undefined,
)
</script>

<template>
  <UiModal v-model="open" :title="title" :description="description" :size="smart ? 'md' : 'sm'">
    <form v-if="match" class="flex flex-col gap-4" @submit.prevent="onSubmit">
      <p v-if="mode === 'time'" class="text-sm text-muted">
        <template v-if="smart">Both teams have to play at this time, and only Staff can change it.</template><template v-else>Sets the agreed time for both teams.</template> Any pending proposal or reschedule request is closed, and the bot posts the
        new time in the matchup channel and both team channels.
      </p>
      <p v-else class="text-sm text-muted">
        Gives the teams more time to agree. The match stays without a time; <template v-if="match.scheduleBy">they still have to play by {{ formatLeagueTime(match.playBy!) }}.</template><template v-else>proposals made from now on count for the new
        deadline.</template>
        <template v-if="match.playBy"> Current deadline: <strong class="text-text">{{ formatLeagueTime(agreeBy(match)!) }}</strong>.</template>
      </p>

      <section v-if="suggestions.length" :aria-labelledby="`${id}-wanted`">
        <h3 :id="`${id}-wanted`" class="eyebrow mb-2 text-muted">Times the teams asked for</h3>
        <ul class="grid grid-cols-1 gap-2 sm:grid-cols-2">
          <li v-for="w in suggestions" :key="w.at">
            <button
              type="button"
              class="ring-focus w-full border px-3 py-2 text-left text-sm hover:border-muted"
              :class="isPicked(Date.parse(w.at)) ? 'border-text bg-surface-2' : 'border-line'"
              :aria-pressed="isPicked(Date.parse(w.at))"
              @click="picked = new Date(w.at)"
            >
              <span class="block font-semibold">{{ formatLeagueTime(w.at) }}</span>
              <span class="text-xs text-muted">{{ w.note }}</span>
            </button>
          </li>
        </ul>
      </section>
      <section v-if="smart" :aria-labelledby="`${id}-slots`">
        <h3 :id="`${id}-slots`" class="eyebrow mb-2 text-muted">Open slots this week (ET)</h3>
        <p v-if="!slots.length" class="text-sm text-muted">No usual slot is free. Pick any time below.</p>
        <dl v-else class="flex flex-col gap-1.5">
          <div v-for="d in slots" :key="d.day" class="flex items-start gap-3">
            <dt class="w-24 shrink-0 pt-1.5 text-sm text-muted">{{ dayName(d.day) }}</dt>
            <dd class="flex flex-wrap gap-1.5">
              <button
                v-for="s in d.slots"
                :key="s.getTime()"
                type="button"
                class="ring-focus tnum border px-2.5 py-1.5 text-sm hover:border-muted"
                :class="isPicked(s.getTime()) ? 'border-text bg-surface-2' : 'border-line'"
                :aria-pressed="isPicked(s.getTime())"
                :aria-label="formatLeagueTime(s.toISOString())"
                @click="picked = s"
              >
                {{ hourName(s) }}
              </button>
            </dd>
          </div>
        </dl>
      </section>

      <UiDateTimePicker v-if="open" v-model="picked" :label="mode === 'time' ? 'Start time' : 'New deadline'" :tz="LEAGUE_TZ" :min="min" class="text-sm" />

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

      <div v-if="warnings.length || refused" class="card-accent flex flex-col gap-3 border border-line bg-surface-2 p-3">
        <ul v-if="warnings.length" class="flex flex-col gap-1 text-sm text-loss" role="alert">
          <li v-for="w in warnings" :key="w">{{ w }}</li>
        </ul>
        <UiCheckbox v-model="override" label="Set this time anyway" description="The audit log will say it went against the scheduling rules." />
      </div>
      <p v-if="error" role="alert" class="text-sm text-loss">{{ error }}</p>
      <PublicLogNotice />
      <div class="flex flex-wrap justify-end gap-2">
        <UiButton variant="ghost" @click="open = false">Cancel</UiButton>
        <UiButton type="submit" :loading="busy">{{ mode === 'time' ? 'Set time' : 'Save deadline' }}</UiButton>
      </div>
    </form>
  </UiModal>
</template>
