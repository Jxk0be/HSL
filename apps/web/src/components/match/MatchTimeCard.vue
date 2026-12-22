<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCard from '@/components/ui/UiCard.vue'
import UiDateTimePicker from '@/components/ui/UiDateTimePicker.vue'
import UiCountdown from '@/components/ui/UiCountdown.vue'
import LeagueTime from './LeagueTime.vue'
import { loadSetTimes, matchTimeActions, useMatchTimeProposals, type TimeProposal } from '@/composables/useMatchActions'
import { useToast } from '@/composables/useToast'
import { afterDeadline, canPickTime, matchTimeProblem, NOTICE_MS, proposalsStillCount, weekStart, type TimedMatch } from '@/lib/matchTime'
import { formatLeagueTime } from '@/lib/time'

/**
 * Team-scheduled matches (rule 6): the deadline, the proposed time waiting for an answer, and the
 * form for captains. The other team's captain or co-captain accepts; the database enforces it all
 * (match_propose_time / match_respond_time / match_cancel_time). Same flow as /schedule in Discord.
 * Playoff rounds 1 and 2 (rule 6.8) use it too: the match keeps its default time unless both teams agree
 * on another one, up to 6 PM ET on the playoff day, and nobody forfeits over it.
 * With `scheduleBy` (Season 2 on) the teams agree by Wednesday 5 PM ET; after that Staff set the time,
 * and a time from Staff is theirs to change.
 */
const props = defineProps<{
  match: TimedMatch & { defaultAt?: string; home: { id: string; tag: string; name: string }; away: { id: string; tag: string; name: string } }
  /** The viewer's team in this match when they captain or co-captain it, else null. */
  captainOf: string | null
}>()
const emit = defineEmits<{ changed: [] }>()

const toast = useToast()
const { proposals, loading, reload } = useMatchTimeProposals(() => props.match.id)
const pending = computed(() => proposals.value.find((p) => p.status === 'pending') ?? null)
const history = computed(() => proposals.value.filter((p) => p.status !== 'pending').slice(0, 5))
const tag = (teamId: string) => (teamId === props.match.home.id ? props.match.home.tag : props.match.away.tag)
const playBy = computed(() => props.match.playBy ?? props.match.scheduledAt)
const open = computed(() => canPickTime(props.match))
const scheduleBy = computed(() => props.match.scheduleBy ?? null)
/** The season's set matches (with scheduleBy: no two within 2 hours). Loaded with the form. */
const others = ref<TimedMatch[]>([])
const myTurn = computed(() => Boolean(props.captainOf && pending.value && pending.value.teamId !== props.captainOf))
/** Gold only when this captain has to act: answer a proposal, or no time agreed and nothing proposed by us. */
const needsAction = computed(
  () => Boolean(props.captainOf && open.value && (myTurn.value || (props.match.timeTbd && !pending.value))),
)
const stillCounts = computed(() => proposalsStillCount(playBy.value))
/** What happens when neither team (or both) proposed in time: playoffs need a winner. */
const neitherOutcome = computed(() => (props.match.stage === 'playoff' ? 'the higher seed advances' : 'both forfeit'))

// Picker in the viewer's time zone, from the match's week on. A time past the deadline is allowed but flagged.
const min = computed(() => new Date(Math.max(Date.now() + (scheduleBy.value ? NOTICE_MS : 3_600_000), weekStart(playBy.value).getTime())))
const proposed = ref<Date | null>(null)
const problem = computed(() => (proposed.value ? matchTimeProblem(proposed.value, props.match, others.value) : null))
const playoff = computed(() => props.match.stage === 'playoff')
/** Playoffs: still at the night's start time, which nobody had to agree on. */
const atDefault = computed(() => playoff.value && props.match.scheduledAt === props.match.defaultAt)
const max = computed(() => (playoff.value || scheduleBy.value ? new Date(playBy.value) : null))
const late = computed(() => Boolean(proposed.value && afterDeadline(proposed.value, props.match)))
const busy = ref(false)
const showForm = ref(false)
watch(showForm, async (v) => {
  if (v && scheduleBy.value) others.value = await loadSetTimes(props.match.id)
})

async function run(p: Promise<{ ok: boolean; message?: string }>, success: string) {
  busy.value = true
  const r = await p
  busy.value = false
  if (!r.ok) {
    toast.error(r.message ?? 'Something went wrong.')
    return false
  }
  toast.success(success)
  await reload()
  emit('changed')
  return true
}

async function submit() {
  if (!proposed.value || problem.value) return
  if (await run(matchTimeActions.propose(props.match.id, proposed.value), 'Time proposed. The other team can accept it here or in Discord.')) {
    showForm.value = false
    proposed.value = null
  }
}
const respond = (p: TimeProposal, accept: boolean) =>
  run(matchTimeActions.respond(p.id, accept), accept ? 'Accepted. The match time is set.' : 'Declined. Propose another time if you have one.')
const cancel = (p: TimeProposal) => run(matchTimeActions.cancel(p.id), 'Proposal withdrawn.')

const STATUS: Record<TimeProposal['status'], { label: string; variant: 'win' | 'loss' | 'neutral' | 'accent' }> = {
  pending: { label: 'Waiting', variant: 'accent' },
  accepted: { label: 'Accepted', variant: 'win' },
  declined: { label: 'Declined', variant: 'loss' },
  expired: { label: 'Expired', variant: 'neutral' },
  cancelled: { label: 'Withdrawn', variant: 'neutral' },
}
</script>

<template>
  <UiCard
    v-if="!loading"
    id="match-time"
    class="scroll-mt-24"
    :accent="needsAction ? 'red' : 'neutral'"
    eyebrow="Schedule"
    :title="match.timeTbd && match.status === 'scheduled' ? 'Set the match time' : 'Match time'"
  >
    <div class="flex flex-col gap-4 text-sm">
      <div v-if="scheduleBy && match.timeTbd && match.status === 'scheduled'" class="flex flex-col gap-1">
        <template v-if="open">
          <p>
            No time agreed yet. Agree on one by <strong><LeagueTime :iso="scheduleBy" /></strong>
            <span class="text-muted"> ({{ formatLeagueTime(scheduleBy) }})</span>, or Staff pick it for you.
          </p>
          <p class="tnum text-muted"><UiCountdown :to="scheduleBy" compact precision="minutes" ended-label="Deadline passed" /> left</p>
        </template>
        <p v-else>The teams didn't agree on a time by the deadline, so Staff are setting it. Both teams have to play at that time.</p>
      </div>
      <p v-else-if="scheduleBy && match.status === 'scheduled'">
        <template v-if="match.timeSetByStaff">Staff set this match for <strong><LeagueTime :iso="match.scheduledAt" /></strong>. Only Staff can change it.</template>
        <template v-else>
          Agreed: <strong><LeagueTime :iso="match.scheduledAt" /></strong>.
          <template v-if="open">Either team can propose a new time until <LeagueTime :iso="scheduleBy" />.</template>
          <template v-else>Only Staff can move it now.</template>
        </template>
      </p>
      <div v-else-if="match.timeTbd && match.status === 'scheduled'" class="flex flex-col gap-1">
        <p>
          No time agreed yet. The match has to <strong>start by <LeagueTime :iso="playBy" /></strong>
          <span class="text-muted"> ({{ formatLeagueTime(playBy) }})</span>.
        </p>
        <p class="tnum text-muted"><UiCountdown :to="playBy" compact precision="minutes" ended-label="Deadline passed" /> left</p>
      </div>
      <p v-else-if="playoff && match.status === 'scheduled'">
        <template v-if="atDefault">Set for <strong><LeagueTime :iso="match.scheduledAt" /></strong> unless both teams agree on another time.</template>
        <template v-else>Agreed: <strong><LeagueTime :iso="match.scheduledAt" /></strong>.</template>
        <template v-if="open">
          A captain or co-captain proposes a time and the other team accepts it. The latest you can pick is
          <LeagueTime :iso="playBy" />.
        </template>
        <template v-else>It's too late to agree on another time.</template>
        <RouterLink to="/rules#6.8" class="link">Rule 6.8</RouterLink>
      </p>
      <p v-else-if="match.status === 'scheduled'">
        Agreed: <strong><LeagueTime :iso="match.scheduledAt" /></strong>. Either team can propose a new time until an hour before the start, as long as it's by
        <LeagueTime :iso="playBy" />.
      </p>

      <div v-if="pending" class="card-accent border border-line bg-surface-2 p-3">
        <p>
          <strong>{{ tag(pending.teamId) }}</strong> proposed
          <strong><LeagueTime :iso="pending.proposedAt" /></strong>
          <span class="text-muted"> ({{ formatLeagueTime(pending.proposedAt) }})</span>.
        </p>
        <div v-if="captainOf" class="mt-3 flex flex-wrap gap-2">
          <template v-if="myTurn">
            <UiButton size="sm" variant="accent" :loading="busy" @click="respond(pending, true)">Accept</UiButton>
            <UiButton size="sm" variant="secondary" :disabled="busy" @click="respond(pending, false)">Decline</UiButton>
          </template>
          <UiButton v-else size="sm" variant="ghost" :disabled="busy" @click="cancel(pending)">Withdraw</UiButton>
        </div>
        <p v-else class="mt-2 text-xs text-muted">Waiting for the other team's captain or co-captain.</p>
      </div>

      <template v-if="captainOf && open">
        <UiButton v-if="!showForm" variant="secondary" class="self-start" @click="showForm = true">
          {{ pending ? 'Propose a different time' : match.timeTbd ? 'Propose a time' : 'Propose a new time' }}
        </UiButton>
        <form v-else class="flex flex-col gap-3" @submit.prevent="submit">
          <UiDateTimePicker v-model="proposed" label="Start time" :min="min" :max="max" describedby="match-time-help" />
          <p id="match-time-help" class="text-xs text-muted">
            <template v-if="scheduleBy">At least 5 hours from now, 2 hours from every other league match, and no later than {{ formatLeagueTime(playBy) }}.</template>
            <template v-else>At least 1 hour from now</template><template v-if="playoff">, and no later than {{ formatLeagueTime(playBy) }}.</template><template v-else-if="!scheduleBy"> and 1 hour from either team's other matches. Play by the deadline.</template>
            <template v-if="pending"> This replaces the time that's waiting for an answer.</template>
          </p>
          <p v-if="problem" class="text-xs text-loss" role="alert">{{ problem }}</p>
          <p v-else-if="late" class="text-xs text-loss" role="alert">
            That's after the deadline. Staff can record a forfeit for a match played late (rule 6).
          </p>
          <div class="flex gap-2">
            <UiButton type="submit" size="sm" :disabled="!proposed || !!problem" :loading="busy">Propose</UiButton>
            <UiButton size="sm" variant="ghost" @click="showForm = false">Cancel</UiButton>
          </div>
        </form>
      </template>

      <p v-if="!scheduleBy && match.timeTbd && match.status === 'scheduled'" class="text-xs text-muted">
        <template v-if="stillCounts">
          If no time is agreed by the deadline, a team that never proposed one (at least 24 hours before the deadline) forfeits. If neither team did, {{ neitherOutcome }}.
        </template>
        <template v-else>
          Less than 24 hours left: if no time is agreed by the deadline, a team that didn't propose a time before now forfeits, and if neither did, {{ neitherOutcome }}.
        </template>
        <RouterLink to="/rules#6" class="link">Rule 6</RouterLink>
      </p>

      <ul v-if="history.length" class="flex flex-col gap-1.5 text-xs text-muted">
        <li v-for="p in history" :key="p.id" class="flex flex-wrap items-center gap-2">
          <UiBadge :variant="STATUS[p.status].variant">{{ p.closedReason === 'time_conflict' ? 'No longer available' : p.closedReason === 'deadline' ? 'Deadline passed' : STATUS[p.status].label }}</UiBadge>
          {{ tag(p.teamId) }} proposed <LeagueTime :iso="p.proposedAt" />
        </li>
      </ul>
    </div>
  </UiCard>
</template>
