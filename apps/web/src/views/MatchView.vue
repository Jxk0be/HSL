<script setup lang="ts">
import UiLoader from '@/components/ui/UiLoader.vue'
import { weekLabel } from '@/lib/preseason'
import { slotName } from '@/lib/bracket'
import { computed, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCard from '@/components/ui/UiCard.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import { useReady } from '@/composables/useReady'
import UiCountdown from '@/components/ui/UiCountdown.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import LeagueTime from '@/components/match/LeagueTime.vue'
import MatchStatus from '@/components/match/MatchStatus.vue'
import BanNotice from '@/components/team/BanNotice.vue'
import BannedTag from '@/components/team/BannedTag.vue'
import { useTeamBans } from '@/composables/useTeamBans'
import ReportStatusPanel from '@/components/report/ReportStatusPanel.vue'
import DisputePanel from '@/components/match/DisputePanel.vue'
import RescheduleCard from '@/components/match/RescheduleCard.vue'
import AvailabilityCard from '@/components/match/AvailabilityCard.vue'
import MatchTimeCard from '@/components/match/MatchTimeCard.vue'
import CheckInCard from '@/components/match/CheckInCard.vue'
import NoShowCard from '@/components/match/NoShowCard.vue'
import PlayerCheckInCard from '@/components/match/PlayerCheckInCard.vue'
import EmergencySubCard from '@/components/match/EmergencySubCard.vue'
import MatchVodReview from '@/components/match/MatchVodReview.vue'
import MatchPreview from '@/components/match/MatchPreview.vue'
import ReplayCard from '@/components/match/ReplayCard.vue'
import MapScoreboard from '@/components/match/MapScoreboard.vue'
import ResultEditorModal from '@/components/admin/ResultEditorModal.vue'
import VetoBoard from '@/components/match/veto/VetoBoard.vue'
import VetoStaffCard from '@/components/match/veto/VetoStaffCard.vue'
import MatchComments from '@/components/match/comments/MatchComments.vue'
import { canPickTime } from '@/lib/matchTime'
import { forfeitScore, winsNeeded } from '@/lib/reporting'
import { mapArt } from '@/lib/mapArt'
import { useMatchCheckins } from '@/composables/useCheckins'
import { useNoShow } from '@/composables/useNoShow'
import { useMatchDetail } from '@/composables/useMatches'
import { useReportStatus } from '@/composables/useReport'
import { useMatchVeto } from '@/composables/useVeto'
import { useToast } from '@/composables/useToast'
import { useAuthStore } from '@/stores/auth'
import { site } from '@/config/site'
import { streamPlatform } from '@/lib/broadcast'

const route = useRoute()
const toast = useToast()
const auth = useAuthStore()
const id = computed(() => (typeof route.params.id === 'string' ? route.params.id : null))
const { match, maps, screenshots, checkins, dispute, loading, reload } = useMatchDetail(id)
const bans = useTeamBans()
const matchBans = computed(() =>
  match.value ? [bans.teamBan(match.value.home.id), bans.teamBan(match.value.away.id)].filter((b) => b !== null) : [],
)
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
/** The other team, for members of either side while the match is still to play (VOD review). */
const scoutTeam = computed(() => {
  const m = match.value
  if (!m || !schedulingFirst.value) return null
  return mySide.value === 'home' ? m.away : m.home
})
/** Everyone else gets the public preview while the match is still to play. */
const showPreview = computed(() => {
  const m = match.value
  return Boolean(m && !mySide.value && ['scheduled', 'checkin_open'].includes(m.status) && maps.value.length === 0)
})
const iReported = computed(() =>
  Boolean(reportStatus.value && (mySide.value === 'home' ? reportStatus.value.homeReportedAt : reportStatus.value.awayReportedAt)),
)

/** Map scores are in: the page leads with the scoreboards. */
const played = computed(() => maps.value.length > 0)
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
  if (!m || !captainOf.value || m.timeTbd || m.scheduleBy) return false
  const start = new Date(m.scheduledAt).getTime()
  const now = Date.now()
  return now >= start - 15 * 60_000 && now <= start + 30 * 60_000 && !checkins.value.some((c) => c.teamId === captainOf.value)
})
// Season 2's regular season: every player checks in for themselves.
const playerCheckins = useMatchCheckins(match, () => Boolean(mySide.value || auth.isAdmin || auth.isCaster))
const needsMyCheckin = computed(() => {
  const s = playerCheckins.state.value
  return Boolean(s?.open && s.people.some((p) => p.id === auth.user?.id && !p.checkedIn))
})
async function setCheckin(isIn: boolean) {
  if (!match.value) return
  const r = await playerCheckins.checkIn(match.value.id, isIn)
  if (!r.ok) toast.error(r.message)
  else toast.success(isIn ? 'You’re checked in. If the match moves, check in again.' : 'You’re not checked in anymore.')
}
async function staffCheckin(c: { userId: string; isIn: boolean; reason: string; done: (error?: string) => void }) {
  if (!match.value) return
  const r = await playerCheckins.staffSet(match.value.id, c.userId, c.isIn, c.reason)
  c.done(r.ok ? undefined : r.message)
  if (r.ok) toast.success(c.isIn ? 'Player checked in' : 'Check-in taken back')
}
// A no-show: the captain's button from 15 minutes after the start, then what was reported.
const noShow = useNoShow(match, () => `${playerCheckins.state.value?.people.filter((p) => p.checkedIn).length}:${maps.value.length}:${auth.team?.id}`)
const showNoShow = computed(() => {
  const s = noShow.state.value
  if (!s) return false
  return s.report ? s.report.stands || Boolean(s.report.overturned && !final.value) : Boolean(captainOf.value && noShow.phase.value && !played.value)
})
async function reportNoShow(done: (error?: string) => void) {
  if (!match.value) return
  const r = await noShow.report(match.value.id)
  done(r.ok ? undefined : r.message)
  if (r.ok) toast.success('No-show reported. Your team wins by forfeit.')
  await reload()
}
async function overturnNoShow(c: { reason: string; done: (error?: string) => void }) {
  if (!match.value) return
  const r = await noShow.overturn(match.value.id, c.reason)
  c.done(r.ok ? undefined : r.message)
  if (r.ok) {
    toast.success('No-show overturned. The match is open again.')
    if (r.bracketExists) toast.error('The playoff bracket was already made. Check its seeds once this match has a result.')
  }
  await reload()
}
const upcoming = computed(() => Boolean(match.value && new Date(match.value.scheduledAt).getTime() > Date.now()))
const series = (side: 'home' | 'away') => {
  const m = match.value
  if (!m) return null
  if (m.status === 'forfeit') return forfeitScore(m, m[side].id)
  return side === 'home' ? m.homeSeries : m.awaySeries
}
const teamName = (teamId: string) =>
  match.value ? (match.value.home.id === teamId ? match.value.home.name : match.value.away.name) : ''

// ---- Map veto ---------------------------------------------------------------------------------
const vetoSource = useMatchVeto(id, () => match.value?.seasonId)
const { veto } = vetoSource
const toPlay = computed(() => Boolean(match.value && !['confirmed', 'forfeit', 'cancelled'].includes(match.value.status)))
/** The board leads the page until map scores are in; then each scoreboard names its picker and sides. */
const showVeto = computed(() => Boolean(veto.value && (veto.value.status === 'running' || !played.value) && match.value?.status !== 'forfeit' && match.value?.status !== 'cancelled'))
const vetoSoon = computed(() => Boolean(match.value && vetoSource.enabled.value && !vetoSource.loading.value && !veto.value && toPlay.value && !played.value && !match.value.timeTbd && mySide.value))
const vetoStaff = computed(() => Boolean(neutralStaff.value && match.value && toPlay.value && !match.value.timeTbd && !vetoSource.loading.value && (veto.value || (vetoSource.enabled.value && !played.value))))
const vetoOn = (n: number) => veto.value?.lineup.find((l) => l.number === n) ?? null
async function actVeto(position: number, choice: string) {
  const r = await vetoSource.act(position, choice)
  if (!r.ok) toast.error(r.message)
}
async function vetoExpired() {
  await vetoSource.touch()
  await vetoSource.reload()
}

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
    <UiLoader v-if="!ready" label="Loading match…" />
    <div v-else-if="!match" class="mx-auto max-w-3xl px-4 py-16 sm:px-6">
      <UiEmptyState title="Match not found" description="This match doesn't exist or was removed.">
        <UiButton to="/matches" variant="secondary">All matches</UiButton>
      </UiEmptyState>
    </div>

    <template v-else>
      <!-- Scoreboard header -->
      <section class="texture-crack relative overflow-hidden border-b border-line bg-surface" aria-labelledby="match-title">
        <div class="pointer-events-none absolute inset-0 bg-gradient-to-b from-transparent to-bg" aria-hidden="true" />
        <div class="relative mx-auto max-w-7xl px-4 py-5 sm:px-6">
          <div class="flex flex-wrap items-center justify-between gap-x-3 gap-y-2 text-sm text-muted">
            <span class="eyebrow-line">
              <template v-if="match.stage === 'playoff'">Playoffs · {{ slotName(match.bracketSlot) ?? weekLabel(match.week) }}</template>
              <template v-else>{{ weekLabel(match.week) }}</template>
              <template v-if="match.bestOf !== 3"> · Best of {{ match.bestOf }}</template>
            </span>
            <span class="flex flex-wrap items-center gap-2">
              <UiBadge v-if="!match.playBy && match.scheduledAt !== match.defaultAt" variant="outline">
                Rescheduled from&nbsp;<LeagueTime :iso="match.defaultAt" />
              </UiBadge>
              <MatchStatus :match="match" />
              <UiButton v-if="match.broadcastLive && match.broadcastUrl" size="sm" variant="accent" :to="{ path: '/watch', query: { match: match.id } }">LIVE · Watch here</UiButton>
              <UiButton v-else-if="!match.vodUrl && match.broadcastUrl" size="sm" :href="match.broadcastUrl" variant="secondary">Watch on {{ streamPlatform(match.broadcastUrl) }}</UiButton>
            </span>
          </div>
          <h1 id="match-title" class="sr-only">{{ match.home.name }} vs {{ match.away.name }}</h1>
          <!-- One row from sm up: name, logo, score with the time under it, logo, name. Phones stack the logo over the name and put the time below. -->
          <div class="mt-4 grid grid-cols-[1fr_auto_1fr] items-center gap-x-3 gap-y-3 sm:mt-2 sm:gap-x-8">
            <RouterLink :to="`/teams/${match.home.id}`" class="flex min-w-0 flex-col items-center gap-2 text-center link-hover sm:flex-row-reverse sm:gap-4 sm:text-right">
              <TeamLogo :tag="match.home.tag" :name="match.home.name" :logo-url="match.home.logoUrl" size="lg" decorative />
              <span class="w-full truncate font-heading text-lg sm:w-auto sm:text-2xl lg:text-3xl">{{ match.home.name }}</span>
              <BannedTag :ban="bans.teamBan(match.home.id)" />
            </RouterLink>
            <div class="text-center" :aria-label="final ? `Series ${series('home')} to ${series('away')}` : 'Not played yet'" role="img">
              <p v-if="final" class="tnum font-heading text-5xl leading-none sm:text-6xl">
                <span :class="match.winnerTeamId === match.home.id ? 'text-text' : 'text-faint'">{{ series('home') }}</span>
                <span class="mx-1 text-faint sm:mx-2">–</span>
                <span :class="match.winnerTeamId === match.away.id ? 'text-text' : 'text-faint'">{{ series('away') }}</span>
              </p>
              <p v-else class="font-heading text-5xl leading-none text-faint sm:text-6xl">VS</p>
            </div>
            <RouterLink :to="`/teams/${match.away.id}`" class="flex min-w-0 flex-col items-center gap-2 text-center link-hover sm:flex-row sm:gap-4 sm:text-left">
              <TeamLogo :tag="match.away.tag" :name="match.away.name" :logo-url="match.away.logoUrl" size="lg" decorative />
              <span class="w-full truncate font-heading text-lg sm:w-auto sm:text-2xl lg:text-3xl">{{ match.away.name }}</span>
              <BannedTag :ban="bans.teamBan(match.away.id)" />
            </RouterLink>
          </div>
          <div class="mt-2 flex flex-wrap items-baseline justify-center gap-x-4 gap-y-1 text-center text-sm">
            <template v-if="match.timeTbd && match.status === 'scheduled'">
              <p class="text-muted">Time not set yet · must start by <LeagueTime :iso="match.scheduledAt" /></p>
              <UiCountdown v-if="upcoming" :to="match.scheduledAt" precision="minutes" ended-label="Deadline passed" />
            </template>
            <template v-else>
              <p class="text-muted"><LeagueTime :iso="match.scheduledAt" /></p>
              <UiCountdown v-if="!final && upcoming" :to="match.scheduledAt" ended-label="Match time" />
            </template>
            <p v-if="match.status === 'forfeit' && match.doubleForfeit" class="text-loss">Double forfeit: a 0–{{ winsNeeded(match.bestOf) }} loss for both teams.</p>
          </div>
          <div v-if="matchBans.length" class="mx-auto mt-4 flex max-w-2xl flex-col gap-2 text-left">
            <BanNotice v-for="b in matchBans" :key="b.teamId" :ban="b" kind="match" />
          </div>

          <!-- Map strip: one line per map, side by side from sm up. -->
          <ol v-if="maps.length" class="mt-4 flex flex-col gap-2 sm:flex-row sm:flex-wrap sm:justify-center" aria-label="Maps">
            <li
              v-for="m in maps"
              :key="m.id"
              class="chamfer chamfer-sm relative isolate flex items-center gap-3 overflow-hidden border bg-bg/60 px-3 py-2 [text-shadow:0_1px_8px_rgb(0_0_0/0.85)]"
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
              <span class="tnum text-sm text-faint">{{ m.number }}</span>
              <span class="flex min-w-0 flex-1 items-baseline gap-2">
                <span class="font-heading text-base leading-tight">{{ m.map }}</span>
                <span class="truncate text-xs text-muted">{{ m.mode }}</span>
              </span>
              <p
                v-if="m.homeScore !== null"
                class="flex items-baseline gap-1.5"
                role="img"
                :aria-label="`${match.home.tag} ${m.homeScore}, ${match.away.tag} ${m.awayScore}`"
              >
                <span class="eyebrow" :class="m.winnerTeamId === match.home.id ? 'text-text' : 'text-muted'">{{ match.home.tag }}</span>
                <span class="tnum font-heading text-lg leading-none" :class="m.winnerTeamId === match.home.id ? 'text-text' : 'text-faint'">{{ m.homeScore }}</span>
                <span class="text-faint">–</span>
                <span class="tnum font-heading text-lg leading-none" :class="m.winnerTeamId === match.away.id ? 'text-text' : 'text-faint'">{{ m.awayScore }}</span>
                <span class="eyebrow" :class="m.winnerTeamId === match.away.id ? 'text-text' : 'text-muted'">{{ match.away.tag }}</span>
              </p>
            </li>
          </ol>
        </div>
      </section>

      <div v-if="showVeto || vetoSoon" class="mx-auto max-w-7xl px-4 pt-5 sm:px-6">
        <VetoBoard
          v-if="veto && showVeto"
          :veto="veto"
          :home="match.home"
          :away="match.away"
          :captain-of="captainOf"
          :skew="vetoSource.skew.value"
          :busy="vetoSource.busy.value"
          :art="vetoSource.art.value"
          @act="actVeto"
          @expired="vetoExpired"
        />
        <p v-else class="chamfer relative border border-line bg-surface px-4 py-3 text-sm text-muted">
          <strong class="text-text">Map veto:</strong> <template v-if="match.scheduleBy">it opens here and in Discord within a minute of the match getting its time.</template><template v-else>it starts here and in Discord as soon as both teams have checked in. Each turn is short, so have a captain, co-captain or manager ready.</template> <RouterLink to="/maps" class="link">See the order</RouterLink>
        </p>
      </div>

      <!--
        Played: scoreboards on the left, everything about the match (time, check-in, reports, staff) in a
        side column. Not played yet: those cards come first, since they're what's needed, side by side at one
        height; a row with fewer cards stretches to fill the width.
        On phones it's one column in the same order.
      -->
      <div class="mx-auto flex max-w-7xl flex-col gap-4 px-4 py-5 sm:px-6" :class="played ? 'lg:flex-row lg:items-start' : ''">
        <div class="flex min-w-0 flex-col gap-4" :class="played ? 'lg:flex-1' : 'order-1'">
          <ReplayCard :match="match" @saved="reload" />
          <section aria-labelledby="maps-title">
            <h2 id="maps-title" class="sr-only">Scoreboards</h2>
            <p v-if="maps.length === 0" class="chamfer relative border border-line bg-surface px-4 py-3 text-sm text-muted sm:px-5">
              {{
                final
                  ? 'This result was recorded without map details.'
                  : match.status === 'cancelled'
                    ? 'This match was canceled.'
                    : 'Map scores appear here once both captains report and the result is confirmed.'
              }}
            </p>
            <div v-else class="flex flex-col gap-4">
              <MapScoreboard v-for="m in maps" :key="m.id" :map="m" :home="match.home" :away="match.away" :veto="vetoOn(m.number)" />
            </div>
          </section>

          <MatchPreview v-if="showPreview" :match="match" />
          <MatchVodReview v-if="scoutTeam && auth.team" :team-id="auth.team.id" :opponent="scoutTeam" />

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

          <MatchComments :match-id="match.id" :season-id="match.seasonId" :match-teams="[match.home, match.away]" :can-moderate="neutralStaff" />
        </div>

        <aside
          aria-label="Match details"
          class="gap-4 empty:hidden"
          :class="played ? 'flex flex-col lg:w-[22rem] lg:shrink-0' : 'flex flex-wrap *:min-w-0 *:grow *:basis-[24rem]'"
        >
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
              Overriding replaces the current result, a forfeit included. You give a reason, and the public audit log records it.
            </p>
            <div class="mt-4 flex flex-wrap gap-2">
              <UiButton v-if="canEnterStats" :to="`/caster/matches/${match.id}`">Enter player stats</UiButton>
              <UiButton variant="secondary" @click="overrideOpen = true">Override scores</UiButton>
            </div>
            <ResultEditorModal v-model="overrideOpen" :match="match" @saved="reload()" />
          </UiCard>

          <VetoStaffCard v-if="vetoStaff" :early="!!match.scheduleBy" :source="vetoSource" :home="match.home" :away="match.away" />

          <DisputePanel v-if="auth.isSignedIn" :class="{ 'order-last basis-full!': !dispute && !played }" :match="match" :captain-of="captainOf" :staff="neutralStaff" @changed="reload()" />
          <UiCard v-else-if="dispute" eyebrow="Dispute" :title="dispute.status === 'open' ? 'Under review' : 'Resolved'">
            <p class="text-sm text-muted">{{ dispute.reason }}</p>
            <p v-if="dispute.resolution" class="mt-3 text-sm"><strong class="text-text">Decision:</strong> {{ dispute.resolution }}</p>
          </UiCard>

          <MatchTimeCard v-if="match.playBy" :class="{ '-order-1': schedulingFirst }" :match="match" :captain-of="captainOf" @changed="reload()" />
          <RescheduleCard
            v-else-if="match.stage === 'regular'"
            :class="{ '-order-1': schedulingFirst }"
            accent="neutral"
            :match="match" :captain-of="captainOf" @changed="reload()" />
          <UiCard v-else-if="match.stage === 'preseason' && captainOf" eyebrow="Match time" title="Preseason match">
            <p class="text-sm text-muted">
              To move it, propose a new time on <RouterLink to="/my-team" class="link">My team</RouterLink> or with
              <code>/preseason</code> in your shared preseason channel. The other captain accepts.
            </p>
          </UiCard>

          <AvailabilityCard
            v-if="match.stage === 'regular' && match.playBy && canPickTime(match) && match.timeTbd && (mySide || auth.isAdmin)"
            :class="{ '-order-1': schedulingFirst }"
            :match="match" :my-side="mySide" :captain-of="captainOf" @changed="reload()" />

          <NoShowCard
            v-if="showNoShow && noShow.state.value"
            class="-order-1"
            :state="noShow.state.value" :phase="noShow.phase.value" :match="match" :captain-of="captainOf" :staff="neutralStaff" :busy="noShow.busy.value"
            @report="reportNoShow" @overturn="overturnNoShow" />
          <PlayerCheckInCard
            v-if="playerCheckins.state.value"
            :class="{ '-order-1': needsMyCheckin }"
            :state="playerCheckins.state.value" :match="match" :me="auth.user?.id ?? null" :on-team="!!mySide"
            :staff="neutralStaff && !['forfeit', 'cancelled'].includes(match.status)" :busy="playerCheckins.busy.value"
            @set="setCheckin" @staff-set="staffCheckin" />
          <CheckInCard v-else-if="!match.timeTbd && !match.scheduleBy" :class="{ '-order-1': needsCheckin }" :accent="needsCheckin ? 'red' : 'neutral'" :match="match" :checkins="checkins" :captain-of="captainOf" @changed="reload()" />

          <EmergencySubCard accent="neutral" :match="match" :captain-of="captainOf" />
        </aside>
      </div>
    </template>
  </div>
</template>
