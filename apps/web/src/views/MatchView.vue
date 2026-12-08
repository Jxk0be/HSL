<script setup lang="ts">
import { weekLabel } from '@/lib/preseason'
import { slotName } from '@/lib/bracket'
import { computed, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCard from '@/components/ui/UiCard.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import { useReady } from '@/composables/useReady'
import UiPageSkeleton from '@/components/ui/UiPageSkeleton.vue'
import UiCountdown from '@/components/ui/UiCountdown.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import MatchStatus from '@/components/match/MatchStatus.vue'
import ReportStatusPanel from '@/components/report/ReportStatusPanel.vue'
import DisputePanel from '@/components/match/DisputePanel.vue'
import RescheduleCard from '@/components/match/RescheduleCard.vue'
import MatchTimeCard from '@/components/match/MatchTimeCard.vue'
import CheckInCard from '@/components/match/CheckInCard.vue'
import EmergencySubCard from '@/components/match/EmergencySubCard.vue'
import ReplayCard from '@/components/match/ReplayCard.vue'
import MapScoreboard from '@/components/match/MapScoreboard.vue'
import ResultEditorModal from '@/components/admin/ResultEditorModal.vue'
import { forfeitScore } from '@/lib/reporting'
import { mapArt } from '@/lib/mapArt'
import { useMatchDetail } from '@/composables/useMatches'
import { useReportStatus } from '@/composables/useReport'
import { useAuthStore } from '@/stores/auth'
import { site } from '@/config/site'
import { streamPlatform } from '@/lib/broadcast'

const route = useRoute()
const auth = useAuthStore()
const id = computed(() => (typeof route.params.id === 'string' ? route.params.id : null))
const { match, maps, screenshots, checkins, dispute, loading, reload } = useMatchDetail(id)
// Only returned to the two teams and staff.
const { status: reportStatus, loading: statusLoading } = useReportStatus(id)
const ready = useReady(() => loading.value || statusLoading.value)

const mySide = computed(() => {
  const m = match.value
  const t = auth.team
  if (!m || !t) return null
  return t.id === m.home.id ? 'home' : t.id === m.away.id ? 'away' : null
})
const canReport = computed(() => {
  const m = match.value
  const t = auth.team
  return Boolean(
    m && t && mySide.value && (t.isCaptain || t.isCoCaptain)
      && !['confirmed', 'forfeit', 'cancelled'].includes(m.status)
      && !m.timeTbd
      && new Date(m.scheduledAt).getTime() <= Date.now(),
  )
})
/** The viewer's team when they captain or co-captain one side of this match. */
const captainOf = computed(() => (mySide.value && (auth.team?.isCaptain || auth.team?.isCoCaptain) ? (auth.team?.id ?? null) : null))
/** Staff who can act here (not on either team). */
/** Team members see the match-time card (proposals, reschedules) first while the match is still to play. */
const schedulingFirst = computed(() => Boolean(mySide.value && match.value && ['scheduled', 'checkin_open'].includes(match.value.status)))
/** Staff not on either team, or any Admin (Admins are never recused). */
const neutralStaff = computed(() => auth.isAdmin && (auth.isOwner || !mySide.value))
const iReported = computed(() =>
  Boolean(reportStatus.value && (mySide.value === 'home' ? reportStatus.value.homeReportedAt : reportStatus.value.awayReportedAt)),
)

const final = computed(() => match.value?.status === 'confirmed' || match.value?.status === 'forfeit')
/** Admins, and Staff not on either team, can override the scores; the server re-checks recusal. */
const canOverride = computed(() => neutralStaff.value && Boolean(match.value) && match.value?.status !== 'cancelled')
const overrideOpen = ref(false)
/**
 * Casters, Admins and Staff not on either team enter player stats once the match has started or has
 * a score: no need to wait for the captains' reports (the stat page and caster_save_stats agree).
 */
const canEnterStats = computed(() => {
  const m = match.value
  if (!m || !(auth.isCaster || auth.isAdmin) || !(auth.isOwner || !mySide.value)) return false
  if (m.status === 'cancelled' || m.status === 'forfeit') return false
  const started = !m.timeTbd && new Date(m.scheduledAt).getTime() <= Date.now()
  return started || maps.value.length > 0
})
/** Check-in is the one card that can need the viewer's action right now (gold accent). */
const needsCheckin = computed(() => {
  const m = match.value
  if (!m || !captainOf.value || m.timeTbd) return false
  const start = new Date(m.scheduledAt).getTime()
  const now = Date.now()
  return now >= start - 15 * 60_000 && now <= start + 30 * 60_000 && !checkins.value.some((c) => c.teamId === captainOf.value)
})
const upcoming = computed(() => Boolean(match.value && new Date(match.value.scheduledAt).getTime() > Date.now()))
const series = (side: 'home' | 'away') => {
  const m = match.value
  if (!m) return null
  if (m.status === 'forfeit') return forfeitScore(m, m[side].id)
  return side === 'home' ? m.homeSeries : m.awaySeries
}
const teamName = (teamId: string) =>
  match.value ? (match.value.home.id === teamId ? match.value.home.name : match.value.away.name) : ''

watch(match, (m) => {
  if (m) document.title = `${m.home.tag} vs ${m.away.tag} · ${site.shortName}`
})

/** The small map art for a hero map tile (bundled small size when there is one). */
function tileArt(m: { map: string; mapImageUrl: string | null }) {
  const a = mapArt({ name: m.map, imageUrl: m.mapImageUrl })
  return a ? (a.srcSm ?? a.src) : null
}
</script>

<template>
  <div>
    <div v-if="!ready" role="status" aria-busy="true">
      <span class="sr-only">Loading match…</span>
      <div class="border-b border-line bg-surface">
        <div class="mx-auto flex max-w-5xl flex-col items-center gap-8 px-4 py-10 sm:px-6 sm:py-14">
          <div class="flex w-full justify-between"><div class="skeleton h-4 w-32 rounded-sm" /><div class="skeleton h-6 w-20 rounded-full" /></div>
          <div class="grid w-full grid-cols-[1fr_auto_1fr] items-center gap-4">
            <div class="flex flex-col items-center gap-3"><div class="skeleton size-20 sm:size-24" /><div class="skeleton h-5 w-28 rounded-sm" /></div>
            <div class="skeleton h-14 w-24" />
            <div class="flex flex-col items-center gap-3"><div class="skeleton size-20 sm:size-24" /><div class="skeleton h-5 w-28 rounded-sm" /></div>
          </div>
          <div class="flex gap-2"><div v-for="n in 5" :key="n" class="skeleton h-10 w-24" /></div>
        </div>
      </div>
      <div class="mx-auto max-w-5xl px-4 py-8 sm:px-6"><UiPageSkeleton variant="panel" /></div>
    </div>
    <div v-else-if="!match" class="mx-auto max-w-3xl px-4 py-16 sm:px-6">
      <UiEmptyState title="Match not found" description="This match doesn't exist or was removed.">
        <UiButton to="/matches" variant="secondary">All matches</UiButton>
      </UiEmptyState>
    </div>

    <template v-else>
      <!-- Scoreboard header -->
      <section class="texture-crack relative overflow-hidden border-b border-line bg-surface" aria-labelledby="match-title">
        <div class="pointer-events-none absolute inset-0 bg-gradient-to-b from-transparent to-bg" aria-hidden="true" />
        <div class="relative mx-auto max-w-5xl px-4 py-10 sm:px-6 sm:py-14">
          <div class="flex flex-wrap items-center justify-between gap-3 text-sm text-muted">
            <span class="eyebrow-line">
              <template v-if="match.stage === 'playoff'">Playoffs · {{ slotName(match.bracketSlot) ?? weekLabel(match.week) }}</template>
              <template v-else>{{ weekLabel(match.week) }}</template>
              <template v-if="match.bestOf !== 3"> · Best of {{ match.bestOf }}</template>
            </span>
            <MatchStatus :match="match" />
          </div>
          <h1 id="match-title" class="sr-only">{{ match.home.name }} vs {{ match.away.name }}</h1>
          <div class="mt-8 grid grid-cols-[1fr_auto_1fr] items-center gap-3 sm:gap-6">
            <RouterLink :to="`/teams/${match.home.id}`" class="flex min-w-0 flex-col items-center gap-3 text-center link-hover">
              <TeamLogo :tag="match.home.tag" :name="match.home.name" :logo-url="match.home.logoUrl" size="xl" decorative />
              <span class="w-full truncate font-heading text-lg sm:text-2xl">{{ match.home.name }}</span>
            </RouterLink>
            <div class="flex flex-col items-center text-center" :aria-label="final ? `Series ${series('home')} to ${series('away')}` : 'Not played yet'">
              <p v-if="final" class="title-xl tnum leading-none">
                <span :class="match.winnerTeamId === match.home.id ? 'text-text' : 'text-faint'">{{ series('home') }}</span>
                <span class="mx-1 text-faint sm:mx-2">–</span>
                <span :class="match.winnerTeamId === match.away.id ? 'text-text' : 'text-faint'">{{ series('away') }}</span>
              </p>
              <p v-else class="title-xl text-faint">VS</p>
            </div>
            <RouterLink :to="`/teams/${match.away.id}`" class="flex min-w-0 flex-col items-center gap-3 text-center link-hover">
              <TeamLogo :tag="match.away.tag" :name="match.away.name" :logo-url="match.away.logoUrl" size="xl" decorative />
              <span class="w-full truncate font-heading text-lg sm:text-2xl">{{ match.away.name }}</span>
            </RouterLink>
          </div>
          <div class="mt-6 flex flex-col items-center gap-2 text-center">
            <template v-if="match.timeTbd && match.status === 'scheduled'">
              <p class="text-muted">Time not set yet · must start by <LeagueTime :iso="match.scheduledAt" /></p>
              <UiCountdown v-if="upcoming" :to="match.scheduledAt" precision="minutes" ended-label="Deadline passed" />
            </template>
            <template v-else>
              <p class="text-muted"><LeagueTime :iso="match.scheduledAt" /></p>
              <UiCountdown v-if="!final && upcoming" :to="match.scheduledAt" ended-label="Match time" />
            </template>
            <p v-if="match.status === 'forfeit' && match.doubleForfeit" class="text-sm text-loss">Double forfeit: no time agreed by the deadline, a 0–2 loss for both teams.</p>
          </div>

          <!-- Map strip -->
          <ol v-if="maps.length" class="mt-8 flex flex-wrap justify-center gap-3 sm:gap-5" aria-label="Maps">
            <li
              v-for="m in maps"
              :key="m.id"
              class="chamfer relative isolate flex w-full items-center gap-4 overflow-hidden border bg-bg/60 px-4 py-3 [text-shadow:0_1px_8px_rgb(0_0_0/0.85)] sm:w-auto sm:min-w-64 sm:gap-5 sm:px-5 sm:py-4"
              :class="m.winnerTeamId ? 'border-line-strong [--chamfer-line:var(--color-line-strong)]' : 'border-line'"
            >
              <!-- The map's art behind the tile, like the scoreboards below, washed dark so the scores stay readable. -->
              <template v-if="tileArt(m)">
                <img
                  :src="tileArt(m)!"
                  alt=""
                  loading="lazy"
                  decoding="async"
                  class="absolute inset-0 -z-20 size-full object-cover grayscale-[0.35]"
                />
                <div class="absolute inset-0 -z-10 bg-gradient-to-r from-bg/90 via-bg/70 to-bg/85" aria-hidden="true" />
              </template>
              <span class="tnum font-heading text-lg text-faint sm:text-xl">{{ m.number }}</span>
              <span class="min-w-0 flex-1">
                <span class="block font-heading text-base leading-tight sm:text-lg">{{ m.map }}</span>
                <span class="block text-xs text-muted sm:text-sm">{{ m.mode }}</span>
              </span>
              <p
                v-if="m.homeScore !== null"
                class="flex items-end gap-2"
                :aria-label="`${match.home.tag} ${m.homeScore}, ${match.away.tag} ${m.awayScore}`"
              >
                <span class="flex flex-col items-end gap-1" aria-hidden="true">
                  <span class="flex items-center gap-1.5">
                    <TeamLogo :tag="match.home.tag" :logo-url="match.home.logoUrl" size="sm" decorative />
                    <span class="eyebrow" :class="m.winnerTeamId === match.home.id ? 'text-text' : 'text-muted'">{{ match.home.tag }}</span>
                  </span>
                  <span class="tnum font-heading text-2xl leading-none sm:text-3xl" :class="m.winnerTeamId === match.home.id ? 'text-text' : 'text-faint'">{{ m.homeScore }}</span>
                </span>
                <span class="tnum pb-0.5 font-heading text-lg leading-none text-faint sm:text-xl" aria-hidden="true">–</span>
                <span class="flex flex-col items-start gap-1" aria-hidden="true">
                  <span class="flex items-center gap-1.5">
                    <TeamLogo :tag="match.away.tag" :logo-url="match.away.logoUrl" size="sm" decorative />
                    <span class="eyebrow" :class="m.winnerTeamId === match.away.id ? 'text-text' : 'text-muted'">{{ match.away.tag }}</span>
                  </span>
                  <span class="tnum font-heading text-2xl leading-none sm:text-3xl" :class="m.winnerTeamId === match.away.id ? 'text-text' : 'text-faint'">{{ m.awayScore }}</span>
                </span>
              </p>
            </li>
          </ol>

          <div class="mt-6 flex flex-wrap justify-center gap-2">
            <UiButton v-if="match.broadcastLive && match.broadcastUrl" variant="accent" :to="{ path: '/watch', query: { match: match.id } }">LIVE · Watch here</UiButton>
            <UiButton v-else-if="match.vodUrl" :to="{ hash: '#replay' }" variant="secondary">Watch the replay</UiButton>
            <UiButton v-else-if="match.broadcastUrl" :href="match.broadcastUrl" variant="secondary">Watch on {{ streamPlatform(match.broadcastUrl) }}</UiButton>
            <UiBadge v-if="!match.playBy && match.scheduledAt !== match.defaultAt" variant="outline">
              Rescheduled from&nbsp;<LeagueTime :iso="match.defaultAt" />
            </UiBadge>
          </div>
        </div>
      </section>

      <div class="mx-auto flex max-w-5xl flex-col gap-6 px-4 py-10 sm:px-6">
        <ReplayCard :match="match" accent="neutral" @saved="reload" />
        <UiCard
          v-if="reportStatus && !['forfeit', 'cancelled'].includes(match.status)"
          :accent="canReport && !iReported ? 'red' : 'neutral'"
          eyebrow="Teams and staff only"
          title="Match reports"
        >
          <ReportStatusPanel :status="reportStatus" :home-tag="match.home.tag" :away-tag="match.away.tag" :my-team-side="mySide" />
          <div v-if="canReport" class="mt-4">
            <UiButton :to="`/report/${match.id}`">{{ iReported ? 'Update your report' : 'Report this match' }}</UiButton>
          </div>
        </UiCard>

        <UiCard v-if="canEnterStats && !canOverride" accent="neutral" eyebrow="Casters and staff" title="Player stats">
          <p class="text-sm text-muted">Enter each player's kills and deaths for this match.</p>
          <div class="mt-4"><UiButton :to="`/caster/matches/${match.id}`">Enter player stats</UiButton></div>
        </UiCard>
        <UiCard v-if="canOverride" accent="neutral" eyebrow="Staff only" :title="canEnterStats ? 'Scores and stats' : 'Override the scores'">
          <p class="text-sm text-muted">
            Set every map's score yourself. This replaces the current result (a forfeit included), settles open map mismatches and
            updates the standings. You give a reason, and the public audit log records it with the old and new scores.
          </p>
          <div class="mt-4 flex flex-wrap gap-2">
            <UiButton v-if="canEnterStats" :to="`/caster/matches/${match.id}`">Enter player stats</UiButton>
            <UiButton variant="secondary" @click="overrideOpen = true">Override scores</UiButton>
          </div>
          <ResultEditorModal v-model="overrideOpen" :match="match" @saved="reload()" />
        </UiCard>

        <DisputePanel v-if="auth.isSignedIn" :match="match" :captain-of="captainOf" :staff="neutralStaff" @changed="reload()" />
        <UiCard v-else-if="dispute" eyebrow="Dispute" :title="dispute.status === 'open' ? 'Under review' : 'Resolved'">
          <p class="text-sm text-muted">{{ dispute.reason }}</p>
          <p v-if="dispute.resolution" class="mt-3 text-sm"><strong class="text-text">Decision:</strong> {{ dispute.resolution }}</p>
        </UiCard>

        <MatchTimeCard v-if="match.playBy" :class="{ '-order-1': schedulingFirst }" :match="match" :captain-of="captainOf" @changed="reload()" />
        <RescheduleCard
          v-else-if="match.stage !== 'preseason'"
          :class="{ '-order-1': schedulingFirst }"
          accent="neutral"
          :match="match" :captain-of="captainOf" @changed="reload()" />
        <UiCard v-else-if="captainOf" eyebrow="Match time" title="Preseason match">
          <p class="text-sm text-muted">
            To move it, propose a new time on <RouterLink to="/my-team" class="link">My team</RouterLink> or with
            <code>/preseason</code> in your shared preseason channel. The other captain accepts.
          </p>
        </UiCard>

        <CheckInCard v-if="!match.timeTbd" :accent="needsCheckin ? 'red' : 'neutral'" :match="match" :checkins="checkins" :captain-of="captainOf" @changed="reload()" />

        <EmergencySubCard accent="neutral" :match="match" :captain-of="captainOf" />

        <section aria-labelledby="maps-title">
          <h2 id="maps-title" class="eyebrow-line mb-3 text-faint">Scoreboards</h2>
          <UiEmptyState
            v-if="maps.length === 0"
            :title="final ? 'No map details' : 'Not played yet'"
            :description="final ? 'This result was recorded without map details.' : 'Map scores appear once both captains report and the result is confirmed.'"
          />
          <div v-else class="flex flex-col gap-4">
            <MapScoreboard v-for="m in maps" :key="m.id" :map="m" :home="match.home" :away="match.away" />
          </div>
        </section>

        <section v-if="screenshots.length" aria-labelledby="shots-title">
          <h2 id="shots-title" class="eyebrow-line mb-1 text-muted">Screenshots</h2>
          <p class="mb-3 text-xs text-muted">Visible to the two teams and league staff only. Until the result is confirmed, each team sees just its own.</p>
          <ul class="grid grid-cols-2 gap-3 sm:grid-cols-3">
            <li v-for="s in screenshots" :key="s.path">
              <a :href="s.url" target="_blank" rel="noopener noreferrer" class="block overflow-hidden border border-line hover:border-line-strong">
                <img :src="s.url" :alt="`Scoreboard screenshot from ${teamName(s.teamId)}`" class="aspect-video w-full object-cover" loading="lazy" />
              </a>
            </li>
          </ul>
        </section>
      </div>
    </template>
  </div>
</template>
