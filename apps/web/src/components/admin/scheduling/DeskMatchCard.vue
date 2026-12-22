<script setup lang="ts">
import { computed, nextTick, ref, useId, useTemplateRef } from 'vue'
import { onClickOutside, onKeyStroke } from '@vueuse/core'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCountdown from '@/components/ui/UiCountdown.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import RecusedNotice from '@/components/admin/RecusedNotice.vue'
import { site } from '@/config/site'
import { weekLabel } from '@/lib/preseason'
import { winsNeeded } from '@/lib/reporting'
import { formatLeagueTime } from '@/lib/time'
import { loadMatchTimeHistory, type DeskHistoryItem } from '@/composables/useSchedulingDesk'
import {
  agreeBy,
  DESK_STATUS_LABELS,
  deskActions,
  deskStatus,
  onDefaultTime,
  isSettled,
  outcomeLabel,
  pastDeadline,
  timeAgo,
  type DeskRow,
} from '@/lib/schedulingDesk'

const props = defineProps<{ match: DeskRow }>()
const emit = defineEmits<{ setTime: []; extend: []; forfeit: [] }>()

const id = useId()
const status = computed(() => deskStatus(props.match))
const late = computed(() => pastDeadline(props.match))
const actions = computed(() => deskActions(props.match))
const anyAction = computed(() => actions.value.setTime || actions.value.extend || actions.value.forfeit)

const badgeVariant = computed(() => {
  if (late.value) return 'loss' as const
  switch (status.value) {
    case 'needs_time':
      return 'accent' as const
    case 'agreed':
    case 'fixed':
      return 'outline' as const
    default:
      return 'neutral' as const
  }
})

const stageLabel = computed(() => {
  const m = props.match
  const when = m.stage === 'playoff' ? `Playoffs · Round ${m.playoffRound ?? 1}` : weekLabel(m.week)
  return m.divisionName ? `${m.divisionName} · ${when}` : when
})

const teamOf = (teamId: string | null) =>
  teamId === props.match.home.id ? props.match.home : teamId === props.match.away.id ? props.match.away : null

const result = computed(() => {
  const m = props.match
  if (m.status === 'cancelled') return 'Canceled'
  if (m.status === 'forfeit') {
    if (m.doubleForfeit) return `Double forfeit (0–${winsNeeded(m.bestOf)} each)`
    const t = teamOf(m.forfeitTeamId)
    return t ? `${t.name} forfeited` : 'Forfeit'
  }
  if (m.status === 'confirmed' && m.homeSeries != null && m.awaySeries != null)
    return `${m.home.tag} ${m.homeSeries}–${m.awaySeries} ${m.away.tag}`
  return null
})

const pendingLine = computed(() => {
  const p = props.match.pending
  if (!p) return null
  const t = teamOf(p.teamId)
  return `${t?.name ?? 'A team'} proposed ${formatLeagueTime(p.proposedAt)}, ${timeAgo(p.createdAt)}`
})

const rescheduleLine = computed(() => {
  const r = props.match.reschedule
  if (!r) return null
  const t = teamOf(r.teamId)
  const verb = { pending: 'asks to move it to', accepted: 'moved it to', declined: 'was declined:', expired: 'expired:', cancelled: 'withdrew' }[r.status]
  return `Reschedule: ${t?.tag ?? 'A team'} ${verb} ${formatLeagueTime(r.proposedAt)}`
})

const discordUrl = computed(() =>
  props.match.channelId && site.discordGuildId
    ? `https://discord.com/channels/${site.discordGuildId}/${props.match.channelId}`
    : null,
)

// History (loaded on first expand)
const showHistory = ref(false)
const history = ref<DeskHistoryItem[] | null>(null)
const historyError = ref<string | null>(null)
async function toggleHistory() {
  showHistory.value = !showHistory.value
  if (showHistory.value && !history.value) {
    const r = await loadMatchTimeHistory(props.match.id)
    if (r.ok) history.value = r.value
    else historyError.value = r.message
  }
}
const historyStatus: Record<string, string> = {
  pending: 'waiting',
  accepted: 'accepted',
  declined: 'declined',
  expired: 'expired',
  cancelled: 'withdrawn',
}

// Phone action menu
const menuOpen = ref(false)
const menu = useTemplateRef<HTMLElement>('menu')
const menuButton = useTemplateRef<HTMLButtonElement>('menuButton')
onClickOutside(menu, () => (menuOpen.value = false), { ignore: [menuButton] })
onKeyStroke('Escape', () => {
  if (!menuOpen.value) return
  menuOpen.value = false
  menuButton.value?.focus()
})
async function toggleMenu() {
  menuOpen.value = !menuOpen.value
  if (menuOpen.value) {
    await nextTick()
    menu.value?.querySelector<HTMLButtonElement>('button')?.focus()
  }
}
function pick(action: 'setTime' | 'extend' | 'forfeit') {
  menuOpen.value = false
  if (action === 'setTime') emit('setTime')
  else if (action === 'extend') emit('extend')
  else emit('forfeit')
}
</script>

<template>
  <article
    class="chamfer relative border bg-surface p-4"
    :class="[
      late ? 'border-loss/50 [--chamfer-line:rgb(240_138_108/0.5)]' : 'border-line [--chamfer-line:var(--color-line)]',
      match.recused ? 'opacity-70' : '',
    ]"
    :aria-labelledby="`${id}-title`"
  >
    <header class="flex flex-wrap items-center gap-2">
      <p class="eyebrow text-faint">{{ stageLabel }}</p>
      <UiBadge :variant="badgeVariant">{{ late ? (match.scheduleBy ? 'Needs a time from Staff' : 'Past deadline') : status === 'agreed' && match.timeSetByStaff ? 'Set by Staff' : DESK_STATUS_LABELS[status] }}</UiBadge>
      <RecusedNotice v-if="match.recused" />
    </header>

    <div class="mt-3 flex flex-wrap items-center justify-between gap-3">
      <h3 :id="`${id}-title`" class="flex min-w-0 flex-wrap items-center gap-x-3 gap-y-1 font-heading text-xl leading-tight">
        <span class="flex min-w-0 items-center gap-2">
          <TeamLogo :tag="match.home.tag" :logo-url="match.home.logoUrl" size="sm" decorative />
          <RouterLink :to="`/teams/${match.home.id}`" class="truncate link-hover">{{ match.home.name }}</RouterLink>
        </span>
        <span class="text-sm text-faint">vs</span>
        <span class="flex min-w-0 items-center gap-2">
          <TeamLogo :tag="match.away.tag" :logo-url="match.away.logoUrl" size="sm" decorative />
          <RouterLink :to="`/teams/${match.away.id}`" class="truncate link-hover">{{ match.away.name }}</RouterLink>
        </span>
      </h3>

      <!-- Actions: buttons from 640px, a menu on phones -->
      <div v-if="anyAction" class="hidden flex-wrap gap-2 sm:flex">
        <UiButton v-if="actions.setTime" size="sm" variant="secondary" @click="emit('setTime')">Set time</UiButton>
        <UiButton v-if="actions.extend" size="sm" variant="secondary" @click="emit('extend')">{{ match.scheduleBy ? 'More time to agree' : 'Extend deadline' }}</UiButton>
        <UiButton v-if="actions.forfeit" size="sm" variant="ghost" @click="emit('forfeit')">Forfeit</UiButton>
      </div>
      <!-- In flow, not a popover: the card's chamfer clip-path would cut off anything outside it. -->
      <div v-if="anyAction" class="w-full sm:hidden">
        <button
          ref="menuButton"
          type="button"
          class="chamfer chamfer-sm relative flex h-11 items-center gap-2 border border-line-strong px-3 text-sm font-semibold ring-focus [--chamfer-line:var(--color-line-strong)]"
          aria-haspopup="menu"
          :aria-expanded="menuOpen"
          :aria-controls="`${id}-menu`"
          @click="toggleMenu"
        >
          Actions
          <svg viewBox="0 0 16 16" class="size-3.5" fill="none" aria-hidden="true"><path d="m4 6 4 4 4-4" stroke="currentColor" stroke-width="1.5" /></svg>
        </button>
        <div
          v-show="menuOpen"
          :id="`${id}-menu`"
          ref="menu"
          role="menu"
          class="chamfer chamfer-sm relative mt-2 flex w-full flex-col border border-line-strong bg-surface-2 py-1 [--chamfer-line:var(--color-line-strong)]"
        >
          <button v-if="actions.setTime" type="button" role="menuitem" class="px-3 py-2.5 text-left text-sm hover:bg-surface-3 focus:bg-surface-3 focus:outline-none" @click="pick('setTime')">Set time</button>
          <button v-if="actions.extend" type="button" role="menuitem" class="px-3 py-2.5 text-left text-sm hover:bg-surface-3 focus:bg-surface-3 focus:outline-none" @click="pick('extend')">{{ match.scheduleBy ? 'More time to agree' : 'Extend deadline' }}</button>
          <button v-if="actions.forfeit" type="button" role="menuitem" class="px-3 py-2.5 text-left text-sm text-loss hover:bg-surface-3 focus:bg-surface-3 focus:outline-none" @click="pick('forfeit')">Forfeit…</button>
        </div>
      </div>
    </div>

    <dl class="mt-3 grid grid-cols-1 gap-x-6 gap-y-1.5 text-sm sm:grid-cols-[auto_1fr]">
      <template v-if="result">
        <dt class="text-muted">Result</dt>
        <dd class="tnum">{{ result }}</dd>
      </template>
      <template v-if="match.timeTbd && match.playBy && !isSettled(match)">
        <dt class="text-muted">{{ match.scheduleBy ? 'Teams agree by' : 'Deadline' }}</dt>
        <dd>
          <LeagueTime :iso="agreeBy(match)!" />
          <span class="text-muted"> · <UiCountdown :to="agreeBy(match)!" compact precision="minutes" ended-label="passed" /><template v-if="match.scheduleBy"> · start by {{ formatLeagueTime(match.playBy) }}</template></span>
        </dd>
      </template>
      <template v-else-if="!match.timeTbd">
        <dt class="text-muted">{{ match.timeSetByStaff ? 'Set by Staff' : !onDefaultTime(match) ? 'Agreed time' : match.playBy ? 'Default time' : 'Fixed time' }}</dt>
        <dd>
          <LeagueTime :iso="match.scheduledAt" />
          <span v-if="match.playBy" class="text-muted"> · {{ match.stage === 'playoff' ? 'teams can pick up to' : match.scheduleBy ? 'start by' : 'deadline' }} {{ formatLeagueTime(match.playBy) }}</span>
        </dd>
      </template>
      <template v-if="pendingLine && !isSettled(match)">
        <dt class="text-muted">Proposal</dt>
        <dd>{{ pendingLine }}</dd>
      </template>
      <template v-if="match.timeTbd && !isSettled(match) && outcomeLabel(match)">
        <dt class="text-muted">Rule 6.6 says (you decide)</dt>
        <dd>{{ outcomeLabel(match) }}</dd>
      </template>
      <template v-if="rescheduleLine">
        <dt class="text-muted">Reschedule</dt>
        <dd>{{ rescheduleLine }}</dd>
      </template>
    </dl>

    <footer class="mt-3 flex flex-wrap items-center gap-x-4 gap-y-2 text-sm">
      <RouterLink :to="`/matches/${match.id}`" class="link">Match page</RouterLink>
      <a v-if="discordUrl" :href="discordUrl" target="_blank" rel="noopener" class="link">Open in Discord</a>
      <button
        v-if="match.proposalCount > 0 || match.reschedule"
        type="button"
        class="link"
        :aria-expanded="showHistory"
        :aria-controls="`${id}-history`"
        @click="toggleHistory"
      >
        {{ showHistory ? 'Hide history' : 'History' }}
      </button>
    </footer>

    <div v-if="showHistory" :id="`${id}-history`" class="mt-3 border-t border-line pt-3">
      <p v-if="historyError" class="text-sm text-loss">{{ historyError }}</p>
      <p v-else-if="!history" class="text-sm text-muted">Loading…</p>
      <p v-else-if="!history.length" class="text-sm text-muted">No proposals or reschedule requests yet.</p>
      <ol v-else class="flex flex-col gap-1.5 text-sm">
        <li v-for="h in history" :key="h.id" class="flex flex-wrap gap-x-2">
          <span class="tnum text-faint">{{ timeAgo(h.createdAt) }}</span>
          <span>
            <strong class="font-semibold">{{ h.teamTag ?? '?' }}</strong>
            {{ h.kind === 'proposal' ? 'proposed' : 'asked to move it to' }} {{ formatLeagueTime(h.proposedAt) }}
            <span v-if="h.byName" class="text-muted">({{ h.byName }})</span>
          </span>
          <span class="text-muted">· {{ historyStatus[h.status] ?? h.status }}<template v-if="h.respondedByName"> by {{ h.respondedByName }}</template></span>
        </li>
      </ol>
    </div>
  </article>
</template>
