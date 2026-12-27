<script setup lang="ts">
import { computed } from 'vue'
import SceneArt from '@/components/brand/SceneArt.vue'
import CardBackdrop from '@/components/cards/CardBackdrop.vue'
import DashboardHero from '@/components/dashboard/DashboardHero.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiStatTile from '@/components/ui/UiStatTile.vue'
import UiCountdown from '@/components/ui/UiCountdown.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import TeamDiscordAlert from '@/components/team/TeamDiscordAlert.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import MatchCard from '@/components/match/MatchCard.vue'
import AchievementCard from '@/components/achievements/AchievementCard.vue'
import { useReady } from '@/composables/useReady'
import { useAchievements } from '@/composables/useAchievements'
import { useDashboard } from '@/composables/useDashboard'
import { nextMatchAction } from '@/lib/nextMatch'
import { useAdminOverview } from '@/composables/useAdmin'
import { useToast } from '@/composables/useToast'
import { closestChallenges } from '@/lib/achievements'
import { weekLabel } from '@/lib/preseason'
import { phaseLabel, stepDates } from '@/lib/seasonPhase'
import { formatLeagueTime } from '@/lib/time'
import { roleLabel } from '@/lib/roles'

const d = useDashboard()
const { auth } = d
const toast = useToast()

const staffOnly = computed(() => auth.isStaff && !auth.isPlayer)
const { overview, loading: overviewLoading } = useAdminOverview()
const { achievements, level, loading: achievementsLoading } = useAchievements(() => (staffOnly.value ? null : auth.user?.id))
const challenges = computed(() => closestChallenges(achievements.value))
const ready = useReady(() => d.loading.value || achievementsLoading.value || (staffOnly.value && overviewLoading.value))

const name = computed(() => auth.profile?.activision_id?.split('#')[0] || auth.displayName)
const match = computed(() => d.nextMatch.value)
const action = computed(() => (match.value ? nextMatchAction(match.value, d.isCaptain.value, Date.now(), d.toCheckIn.value.some((m) => m.id === match.value?.id)) : null))
const roster = computed(() => d.team.value?.roster ?? [])

// ---- Hero -------------------------------------------------------------------------
const heroTeam = computed(() => {
  const t = auth.team
  if (!t) return null
  const role = t.role === 'manager' ? (t.isCaptain ? 'Captain · Manager' : 'Manager') : t.isCaptain ? 'Captain' : t.isCoCaptain ? 'Co-captain' : t.role === 'starter' ? 'Starter' : 'Sub'
  return { id: t.id, name: t.name, tag: t.tag, logoUrl: t.logo_url, role }
})
const heroSeason = computed(() =>
  d.season.value ? { name: d.season.value.name, phase: d.phase.value ? phaseLabel(d.phase.value) : '' } : null,
)
const stepNotes = computed(() => {
  const s = d.season.value
  if (!s) return {}
  return { signups: s.status === 'signups' ? 'Open now' : 'Closed', ...stepDates(s) }
})
const heroStats = computed(() => {
  if (staffOnly.value) {
    const role = roleLabel(auth.isOwner ? 'owner' : auth.isAdmin ? 'admin' : 'caster')
    return [{ label: 'Role', value: role }]
  }
  const s = d.seasonLine.value
  const out = [
    { label: 'K/D', value: s?.kd != null ? Number(s.kd).toFixed(2) : '–', hint: s ? `${s.kills}–${s.deaths}` : undefined },
    { label: 'Map win %', value: s ? `${Math.round(Number(s.win_pct))}%` : '–' },
    { label: 'Maps', value: String(s?.maps_played ?? 0) },
  ]
  const st = d.standing.value
  if (auth.team) out.push({ label: 'Team', value: st ? `#${st.rank}` : '–', hint: st ? `${st.wins}–${st.losses}` : undefined })
  return out
})

// ---- Next match --------------------------------------------------------------------
const actionButton = computed(() => {
  const m = match.value
  if (!m) return null
  switch (action.value) {
    case 'schedule':
      return { label: 'Pick a time', to: { path: `/matches/${m.id}`, hash: '#match-time' } }
    case 'checkin':
      return { label: 'Check in', to: { path: `/matches/${m.id}`, hash: '#check-in' } }
    case 'report':
      return { label: 'Report result', to: `/report/${m.id}` }
    case 'watch':
      return { label: 'Watch live', to: `/watch?match=${m.id}` }
    default:
      return null
  }
})

async function answer(id: string, accept: boolean) {
  const r = await d.respondInvite(id, accept)
  if (!r.ok) toast.error(r.message)
  else toast.success(accept ? 'Welcome to the team.' : 'Invite declined.')
}

const adminTiles = computed(() => {
  const o = overview.value
  if (!o) return []
  return [
    { label: 'Open mismatches', value: o.open_mismatch_matches, to: '/admin/mismatches' },
    { label: 'Open disputes', value: o.open_disputes, to: '/admin/disputes' },
    { label: 'Teams to approve', value: o.pending_teams, to: '/admin/season' },
    { label: 'Roster requests', value: o.pending_roster_requests, to: '/admin/rosters' },
  ]
})

const roleWord = (p: { isCaptain: boolean; isCoCaptain: boolean; role: string }) =>
  p.role === 'manager' ? (p.isCaptain ? 'Captain · Manager' : 'Manager') : p.isCaptain ? 'Captain' : p.isCoCaptain ? 'Co-captain' : p.role === 'starter' ? 'Starter' : 'Sub'
</script>

<template>
  <div>
    <UiLoadGate :ready="ready" label="Loading your dashboard…">
      <DashboardHero
        :name="name"
        :avatar-url="auth.avatarUrl"
        :calling-card="staffOnly ? null : (auth.profile?.calling_card ?? null)"
        :team="heroTeam"
        :season="heroSeason"
        :level="staffOnly ? null : level"
        :stats="heroStats"
        :last5="d.standing.value?.last5 ?? []"
        :steps="d.steps.value"
        :phase-key="d.phase.value"
        :step-notes="stepNotes"
      >
        <template #actions>
          <UiButton v-if="staffOnly" to="/admin" variant="accent">Control center</UiButton>
          <template v-else-if="auth.user">
            <UiButton v-if="auth.team" to="/my-team" size="sm">My team</UiButton>
            <UiButton :to="`/players/${auth.user.id}`" variant="secondary" size="sm">My profile</UiButton>
          </template>
        </template>
      </DashboardHero>

      <div class="mx-auto grid max-w-7xl grid-cols-1 gap-6 px-4 py-6 sm:px-6 lg:grid-cols-[minmax(0,1fr)_22rem]">
        <!-- Staff-only accounts -->
        <section v-if="staffOnly" class="lg:col-span-2" aria-labelledby="dash-admin">
          <h2 id="dash-admin" class="eyebrow-line mb-3 text-muted">Admin queues</h2>
          <div class="grid grid-cols-2 gap-3 md:grid-cols-4">
            <UiStatTile v-for="t in adminTiles" :key="t.label" :label="t.label" :value="t.value" :to="t.to" :accent="t.value > 0 ? 'red' : 'neutral'" />
          </div>
        </section>

        <template v-else>
          <!-- Rule 3.13: teammates who aren't in the league Discord (renders nothing when everyone is in) -->
          <TeamDiscordAlert
            v-if="d.team.value"
            class="lg:col-span-2"
            title="Your team"
            :status="d.discordStatus.value"
            :roster="d.team.value.roster"
            :can-manage="d.isCaptain.value"
          />

          <div class="flex min-w-0 flex-col gap-8">
            <!-- Next match: the poster, and beside it the clock and what to do -->
            <section v-if="match && auth.team" aria-labelledby="dash-next">
              <h2 id="dash-next" class="eyebrow-line mb-3 text-muted">Your next match · {{ weekLabel(match.week) }}</h2>
              <div class="grid grid-cols-1 gap-3 sm:grid-cols-[minmax(0,1fr)_15rem]">
                <MatchCard :match="match" />
                <div
                  class="chamfer texture-crack relative flex flex-col justify-center gap-3 border bg-surface p-5"
                  :class="actionButton ? 'card-accent border-line' : 'border-line'"
                >
                  <template v-if="match.timeTbd">
                    <p class="eyebrow text-muted">No time agreed</p>
                    <p class="text-3xl"><UiCountdown :to="match.scheduledAt" /></p>
                    <p class="text-sm text-muted">to agree on a time and play. Must start by <LeagueTime :iso="match.scheduledAt" />.</p>
                  </template>
                  <template v-else>
                    <p class="eyebrow text-muted">Starts</p>
                    <p class="text-3xl"><UiCountdown :to="match.scheduledAt" /></p>
                    <p class="text-sm text-muted"><LeagueTime :iso="match.scheduledAt" /></p>
                  </template>
                  <div class="mt-1 flex flex-col gap-2">
                    <UiButton v-if="actionButton" variant="accent" :to="actionButton.to">{{ actionButton.label }}</UiButton>
                    <UiButton :variant="actionButton ? 'secondary' : 'primary'" :to="`/matches/${match.id}`">Match page</UiButton>
                    <UiButton variant="ghost" size="sm" to="/my-team#vod-review">Scout them: VOD review</UiButton>
                  </div>
                </div>
              </div>
            </section>
            <section v-else-if="auth.team" class="chamfer relative isolate overflow-hidden border border-line bg-bg p-6 sm:py-10" aria-labelledby="dash-next">
              <SceneArt name="lineup" panel />
              <h2 id="dash-next" class="font-heading text-2xl">No match on the schedule</h2>
              <p class="mt-1 max-w-sm text-muted">Your next match shows up here once the schedule is out.</p>
              <div class="mt-4"><UiButton to="/matches" variant="secondary">See the schedule</UiButton></div>
            </section>
            <section v-else class="chamfer card-accent relative isolate overflow-hidden border border-line bg-bg p-6 sm:py-10" aria-labelledby="dash-fa">
              <SceneArt name="lone" panel />
              <h2 id="dash-fa" class="font-heading text-2xl">You're a free agent</h2>
              <p class="mt-1 max-w-sm text-muted">
                {{
                  d.faPost.value?.active
                    ? 'Your free agent post is live. Captains can invite you from the board.'
                    : 'Post on the Free Agents board so captains can find you, or browse teams that are recruiting.'
                }}
              </p>
              <div class="mt-4 flex flex-wrap gap-2">
                <UiButton :variant="d.faPost.value?.active ? 'primary' : 'accent'" to="/free-agents">{{ d.faPost.value?.active ? 'View the board' : 'Post as a free agent' }}</UiButton>
                <UiButton to="/teams-recruiting" variant="secondary">Teams recruiting</UiButton>
                <UiButton v-if="auth.canPlay && d.season.value?.status === 'signups'" to="/my-team" variant="secondary">Create a team</UiButton>
              </div>
            </section>

            <!-- Your team's roster -->
            <section v-if="auth.team && roster.length" aria-labelledby="dash-team">
              <div class="mb-3 flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1">
                <h2 id="dash-team" class="eyebrow-line text-muted">Your roster</h2>
                <p v-if="d.season.value?.roster_lock_at" class="text-sm text-muted">
                  Roster lock:
                  <span class="tnum text-text"><UiCountdown :to="d.season.value.roster_lock_at" ended-label="Locked" compact /></span>
                </p>
              </div>
              <ul class="grid grid-cols-1 gap-2 sm:grid-cols-2 xl:grid-cols-3">
                <CardBackdrop
                  v-for="p in roster"
                  :key="p.userId"
                  as="li"
                  :card="p.callingCard"
                  still
                  class="chamfer relative border border-line"
                  :class="p.callingCard ? '' : 'bg-surface'"
                >
                  <RouterLink :to="`/players/${p.userId}`" class="link-hover flex items-center gap-3 px-3 py-2.5">
                    <UiAvatar :src="p.avatarUrl" :name="p.name" size="sm" decorative />
                    <span class="min-w-0 flex-1 truncate font-semibold">{{ p.name }}</span>
                    <UiBadge :variant="p.role === 'starter' ? 'accent' : 'neutral'">{{ roleWord(p) }}</UiBadge>
                  </RouterLink>
                </CardBackdrop>
              </ul>
            </section>

            <section v-if="challenges.length && auth.user" aria-labelledby="dash-challenges">
              <div class="mb-3 flex items-baseline justify-between gap-3">
                <h2 id="dash-challenges" class="eyebrow-line text-muted">Closest challenges</h2>
                <RouterLink :to="`/players/${auth.user.id}/achievements`" class="link text-sm">All achievements</RouterLink>
              </div>
              <ul class="grid grid-cols-1 gap-3 md:grid-cols-3">
                <li v-for="a in challenges" :key="a.id" class="grid"><AchievementCard :achievement="a" /></li>
              </ul>
            </section>
          </div>

          <!-- Side column -->
          <aside class="flex min-w-0 flex-col gap-6">
            <section
              class="chamfer relative border border-line bg-surface p-5"
              :class="d.todoCount.value ? 'card-accent' : ''"
              aria-labelledby="dash-todo"
            >
              <h2 id="dash-todo" class="flex items-center gap-2 font-heading text-xl">
                To do
                <span v-if="d.todoCount.value" class="tnum bg-accent px-1.5 text-sm text-on-accent">{{ d.todoCount.value }}</span>
              </h2>
              <ul class="mt-3 flex flex-col divide-y divide-line text-sm">
                <li v-if="auth.isPlayer && !auth.canPlay" class="py-3">
                  <RouterLink to="/profile" class="link">
                    {{ auth.rankStatus === 'needs_exception' ? 'Rank exception pending admin review' : 'Finish your profile to play' }}
                  </RouterLink>
                </li>
                <li v-for="inv in d.invites.value" :key="inv.id" class="flex flex-col gap-2 py-3">
                  <span class="min-w-0">Invite from <b class="text-text">{{ inv.team.name }}</b></span>
                  <span class="flex gap-2">
                    <UiButton size="sm" :loading="d.inviteBusy.value === inv.id" @click="answer(inv.id, true)">Accept</UiButton>
                    <UiButton size="sm" variant="ghost" :disabled="d.inviteBusy.value === inv.id" @click="answer(inv.id, false)">Decline</UiButton>
                  </span>
                </li>
                <li v-for="r in d.esubRequests.value" :key="r.id" class="py-3">
                  <RouterLink to="/profile" class="link-hover">
                    Emergency sub for <b>{{ r.team.tag }}</b> ({{ r.match.home }} vs {{ r.match.away }})
                  </RouterLink>
                </li>
                <li v-for="r in d.reschedulesForMe.value" :key="r.id" class="py-3">
                  <RouterLink :to="`/matches/${r.match.id}`" class="link-hover">
                    Reschedule request: {{ r.match.home.tag }} vs {{ r.match.away.tag }} to
                    <span class="text-text">{{ formatLeagueTime(r.proposedAt) }}</span>
                  </RouterLink>
                </li>
                <li v-for="m in d.toSchedule.value" :key="`s-${m.id}`" class="py-3">
                  <RouterLink :to="{ path: `/matches/${m.id}`, hash: '#match-time' }" class="link-hover">
                    Set a time for {{ m.home.tag }} vs {{ m.away.tag }}
                    <span class="block text-muted">{{ m.scheduleBy ? `Agree by ${formatLeagueTime(m.scheduleBy)}` : `Must start by ${formatLeagueTime(m.scheduledAt)}` }}</span>
                  </RouterLink>
                </li>
                <li v-for="m in d.toCheckIn.value" :key="`c-${m.id}`" class="py-3">
                  <RouterLink :to="{ path: `/matches/${m.id}`, hash: '#check-in' }" class="link-hover">
                    Check in for {{ m.home.tag }} vs {{ m.away.tag }}
                    <span class="block text-muted">Before {{ formatLeagueTime(m.scheduledAt) }}</span>
                  </RouterLink>
                </li>
                <li v-for="m in d.toVetoTurn.value" :key="`v-${m.id}`" class="py-3">
                  <RouterLink :to="{ path: `/matches/${m.id}`, hash: '#veto' }" class="link-hover">Your turn in the map veto: {{ m.home.tag }} vs {{ m.away.tag }}</RouterLink>
                </li>
                <li v-for="m in d.toReport.value" :key="m.id" class="py-3">
                  <RouterLink :to="`/report/${m.id}`" class="link-hover">Report {{ m.home.tag }} vs {{ m.away.tag }}</RouterLink>
                </li>
                <li v-for="m in d.disputed.value" :key="m.id" class="py-3">
                  <RouterLink :to="`/matches/${m.id}`" class="link-hover">Dispute open: {{ m.home.tag }} vs {{ m.away.tag }}</RouterLink>
                </li>
                <li v-if="d.applicationTodo.value" class="py-3">
                  <RouterLink to="/team-application" class="link-hover">{{ d.applicationTodo.value }}</RouterLink>
                </li>
                <li v-if="d.awardsVote.value" class="py-3">
                  <RouterLink to="/awards" class="link-hover">Vote for the season awards</RouterLink>
                </li>
                <li v-if="d.pickem.needsBracket.value" class="py-3">
                  <RouterLink to="/pickem#playoffs" class="link-hover">Make your playoff pick'em bracket</RouterLink>
                </li>
                <li v-else-if="d.pickem.matchesLeft.value" class="py-3">
                  <RouterLink to="/pickem#weekly" class="link-hover">
                    Pick'em: <span class="tnum">{{ d.pickem.matchesLeft.value }}</span> {{ d.pickem.matchesLeft.value === 1 ? 'match' : 'matches' }} to pick this week
                  </RouterLink>
                </li>
                <li v-if="!d.todoCount.value && (auth.canPlay || !auth.isPlayer)" class="py-3 text-muted">You're all caught up.</li>
              </ul>
            </section>

            <p v-if="d.milestone.value" class="chamfer relative border border-line bg-surface p-5">
              <span class="eyebrow block text-muted">{{ d.milestone.value.label }}</span>
              <span class="mt-1 block text-2xl"><UiCountdown :to="d.milestone.value.at.toISOString()" /></span>
            </p>

            <section aria-labelledby="dash-results">
              <div class="mb-3 flex items-baseline justify-between gap-3">
                <h2 id="dash-results" class="eyebrow-line text-muted">Latest results</h2>
                <RouterLink to="/matches" class="link text-sm">All matches</RouterLink>
              </div>
              <ul v-if="d.divisionResults.value.length" class="flex flex-col gap-2">
                <li v-for="m in d.divisionResults.value" :key="m.id"><MatchCard :match="m" layout="row" /></li>
              </ul>
              <p v-else class="text-sm text-muted">No results yet.</p>
            </section>
          </aside>
        </template>
      </div>
    </UiLoadGate>
  </div>
</template>
