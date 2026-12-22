<script setup lang="ts">
import { computed, ref } from 'vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCard from '@/components/ui/UiCard.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import LeagueTime from './LeagueTime.vue'
import { CHECKIN_NEEDED, type CheckinState } from '@/lib/checkin'

/**
 * Every player checks in for themselves, from the moment the match has a time until it starts. Same
 * check-in as the button in the matchup channel. Staff add or take off a player with a public reason.
 */
const props = defineProps<{
  state: CheckinState
  match: { scheduledAt: string; home: { id: string; name: string; tag: string }; away: { id: string; name: string; tag: string } }
  me: string | null
  /** The viewer is on one of the two teams. */
  onTeam?: boolean
  staff?: boolean
  busy?: boolean
}>()
const emit = defineEmits<{
  set: [isIn: boolean]
  staffSet: [change: { userId: string; isIn: boolean; reason: string; done: (error?: string) => void }]
}>()

const mine = computed(() => props.state.people.find((p) => p.id === props.me) ?? null)
const needsMe = computed(() => props.state.open && Boolean(mine.value && !mine.value.checkedIn))
const teams = computed(() =>
  [props.match.home, props.match.away].map((t) => {
    const people = props.state.people.filter((p) => p.teamId === t.id)
    return { ...t, in: people.filter((p) => p.checkedIn), out: people.filter((p) => !p.checkedIn) }
  }),
)

// ---- Staff --------------------------------------------------------------------------------------
const open = ref(false)
const userId = ref('')
const reason = ref('')
const error = ref('')
/** An approved emergency sub is always in: Staff decide that on the request. */
const options = computed(() =>
  teams.value.flatMap((t) =>
    [...t.out, ...t.in].filter((p) => !p.emergency).map((p) => ({ value: p.id, label: `${t.tag} · ${p.name} (${p.checkedIn ? 'checked in' : 'not checked in'})` })),
  ),
)
const picked = computed(() => props.state.people.find((p) => p.id === userId.value) ?? null)
function show() {
  userId.value = reason.value = error.value = ''
  open.value = true
}
function submit() {
  const p = picked.value
  if (!p) return void (error.value = 'Choose a player.')
  if (!reason.value.trim()) return void (error.value = 'Give a reason. It goes in the public audit log.')
  emit('staffSet', {
    userId: p.id,
    isIn: !p.checkedIn,
    reason: reason.value.trim(),
    done: (message) => {
      if (message) error.value = message
      else open.value = false
    },
  })
}
</script>

<template>
  <UiCard id="check-in" class="scroll-mt-24" :accent="needsMe ? 'red' : 'neutral'" eyebrow="Teams and staff only" title="Check-in">
    <div class="flex flex-col gap-4 text-sm">
      <p class="text-muted">
        <template v-if="state.open">
          Every player checks in for themselves, before <LeagueTime :iso="match.scheduledAt" />. Each team needs {{ CHECKIN_NEEDED }}, and only
          players who are checked in can play or sub in.
        </template>
        <template v-else>Check-in closed when the match started. Only these players can play. Staff can still add someone.</template>
      </p>

      <div v-if="mine && state.open && !mine.emergency" class="flex flex-wrap items-center gap-3">
        <template v-if="mine.checkedIn">
          <span class="font-semibold text-win">You’re checked in.</span>
          <UiButton size="sm" variant="ghost" :loading="busy" @click="emit('set', false)">I can’t play</UiButton>
        </template>
        <UiButton v-else variant="accent" :loading="busy" @click="emit('set', true)">Check in</UiButton>
      </div>
      <p v-else-if="onTeam && !mine && state.open" class="text-muted">
        You can’t check in for this match: managers and players marked out don’t play.
      </p>

      <div class="grid grid-cols-2 gap-4">
        <section v-for="t in teams" :key="t.id" class="min-w-0" :aria-label="`${t.name} check-in`">
          <h3 class="flex items-baseline justify-between gap-2 border-b border-line pb-1.5">
            <span class="truncate font-heading text-lg">{{ t.tag }}</span>
            <span class="tnum" :class="t.in.length >= CHECKIN_NEEDED ? 'text-win' : 'text-muted'" :aria-label="`${t.in.length} of ${CHECKIN_NEEDED} needed players checked in`">{{ t.in.length }}/{{ CHECKIN_NEEDED }}</span>
          </h3>
          <ul class="mt-2 flex flex-col gap-1">
            <li v-for="p in [...t.in, ...t.out]" :key="p.id" class="flex min-w-0 items-baseline gap-1.5" :class="p.checkedIn ? '' : 'text-faint'">
              <span aria-hidden="true" :class="p.checkedIn ? 'text-win' : ''">{{ p.checkedIn ? '✓' : '–' }}</span>
              <span class="truncate">{{ p.name }}</span>
              <span v-if="p.emergency" class="shrink-0 text-xs text-muted">e-sub</span>
              <span v-else-if="p.checkedIn && p.byStaff" class="shrink-0 text-xs text-muted">by Staff</span>
              <span class="sr-only">{{ p.checkedIn ? 'checked in' : 'not checked in' }}</span>
            </li>
          </ul>
        </section>
      </div>

      <UiButton v-if="staff" size="sm" variant="secondary" class="self-start" @click="show">Change a check-in</UiButton>
    </div>

    <UiModal v-model="open" title="Change a check-in" description="Add a player who is there but not checked in, or take one off.">
      <form class="flex flex-col gap-4" @submit.prevent="submit">
        <UiSelect v-model="userId" label="Player" placeholder="Choose a player" :options="options" required />
        <label class="flex flex-col gap-1.5">
          <span class="eyebrow text-muted">Reason *</span>
          <textarea v-model="reason" rows="2" maxlength="500" class="border border-line-strong bg-surface-2 px-3 py-2" />
        </label>
        <p v-if="error" class="text-loss" role="alert">{{ error }}</p>
        <PublicLogNotice />
        <div class="flex justify-end gap-2">
          <UiButton variant="ghost" @click="open = false">Cancel</UiButton>
          <UiButton type="submit" :loading="busy">{{ picked?.checkedIn ? 'Take them off' : 'Check them in' }}</UiButton>
        </div>
      </form>
    </UiModal>
  </UiCard>
</template>
