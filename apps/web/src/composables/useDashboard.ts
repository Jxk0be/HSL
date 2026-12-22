import { computed } from 'vue'
import { useAuthStore } from '@/stores/auth'
import { useActiveSeason } from './useActiveSeason'
import { useSeasonSchedule, type MatchCardData } from './useMatches'
import { useApplicationTodo } from '@/composables/useTeamApplication'
import { useAwardsTodo } from './useAwards'
import { usePickemTodo } from './usePickem'
import { useMyInvites } from './useInvites'
import { useMyEmergencySubRequests } from './useEmergencySubs'
import { useTeamRequests } from './useMatchActions'
import { useTeam } from './useTeams'
import { useTeamDiscordPresence } from './useDiscordPresence'
import { usePlayerStats, useStandings } from './useStats'
import { useMyFreeAgentPost } from './useFreeAgentPost'
import { useMyCheckins } from './useCheckins'
import { hasPlayerCheckin, needsMyCheckin } from '@/lib/checkin'
import { canPickTime } from '@/lib/matchTime'
import { getSeasonPhase, nextMilestone, seasonSteps } from '@/lib/seasonPhase'

const SETTLED = ['confirmed', 'forfeit', 'cancelled'] as const
const CHECKIN_OPEN_MS = 15 * 60_000
const CHECKIN_CLOSE_MS = 30 * 60_000

export type NextMatchAction = 'schedule' | 'checkin' | 'report' | 'watch' | 'view'

/** What the signed-in player should do next on their own next match. */
export function nextMatchAction(m: MatchCardData, isCaptain: boolean, now = Date.now(), needsMe = false): NextMatchAction {
  // Team-scheduled with no agreed time: scheduledAt is only the deadline.
  if (m.timeTbd) return isCaptain && m.status === 'scheduled' ? 'schedule' : 'view'
  const start = new Date(m.scheduledAt).getTime()
  if (m.broadcastLive) return 'watch'
  if (needsMe) return 'checkin'
  if (isCaptain && !hasPlayerCheckin(m) && now >= start - CHECKIN_OPEN_MS && now <= start + CHECKIN_CLOSE_MS && m.status !== 'disputed') {
    return 'checkin'
  }
  if (isCaptain && now >= start && m.status !== 'disputed') return 'report'
  return 'view'
}

/**
 * Everything the dashboard shows, composed from the existing hooks (each runs its own query in
 * parallel; no dashboard-specific SQL).
 */
export function useDashboard() {
  const auth = useAuthStore()
  const teamId = computed(() => auth.team?.id ?? null)
  const isCaptain = computed(() => Boolean(auth.team?.isCaptain || auth.team?.isCoCaptain))

  const { season, loading: seasonLoading } = useActiveSeason()
  const { matches, loading: scheduleLoading } = useSeasonSchedule()
  const { invites, loading: invitesLoading, busyId: inviteBusy, respond: respondInvite } = useMyInvites()
  const { requests: esubRequests, loading: esubLoading } = useMyEmergencySubRequests()
  const { requests: reschedules, loading: reschedulesLoading } = useTeamRequests(teamId)
  const { team, loading: teamLoading } = useTeam(teamId)
  const { rows: standings, loading: standingsLoading } = useStandings(() => season.value?.id, null)
  const { rows: myStats, loading: statsLoading } = usePlayerStats(() => auth.user?.id)
  const { post: faPost, loading: faPostLoading } = useMyFreeAgentPost()
  const { status: discordStatus, loading: discordLoading } = useTeamDiscordPresence(teamId)

  /** True until every hook above has finished its first load. */
  const loading = computed(
    () =>
      seasonLoading.value ||
      scheduleLoading.value ||
      invitesLoading.value ||
      esubLoading.value ||
      reschedulesLoading.value ||
      teamLoading.value ||
      standingsLoading.value ||
      statsLoading.value ||
      faPostLoading.value ||
      discordLoading.value,
  )

  const myMatches = computed(() =>
    teamId.value ? matches.value.filter((m) => m.home.id === teamId.value || m.away.id === teamId.value) : [],
  )
  const nextMatch = computed(() =>
    myMatches.value.find((m) => !(SETTLED as readonly string[]).includes(m.status)) ?? null,
  )
  const lastResult = computed(
    () => [...myMatches.value].reverse().find((m) => m.status === 'confirmed' || m.status === 'forfeit') ?? null,
  )
  const hasPreseason = computed(() => matches.value.some((m) => m.stage === 'preseason'))

  const now = Date.now()
  const toReport = computed(() =>
    isCaptain.value
      ? myMatches.value.filter(
          (m) =>
            !m.timeTbd &&
            new Date(m.scheduledAt).getTime() <= now &&
            ['checkin_open', 'live', 'awaiting_reports', 'scheduled'].includes(m.status),
        )
      : [],
  )
  /** Matches the viewer has to check in for themselves. Managers don't play. */
  const { done: checkedInFor } = useMyCheckins()
  const toCheckIn = computed(() => {
    const done = checkedInFor.value
    return done && auth.team?.role !== 'manager' ? myMatches.value.filter((m) => needsMyCheckin(m, done, now)) : []
  })
  const disputed = computed(() => myMatches.value.filter((m) => m.status === 'disputed'))
  /** Captains: this week's (and next week's) matches they still have to set a time for (rule 6). */
  const toSchedule = computed(() =>
    isCaptain.value
      ? myMatches.value.filter(
          (m) => m.timeTbd && canPickTime(m, now) && m.playBy && new Date(m.playBy).getTime() - now < 8 * 24 * 3600_000,
        )
      : [],
  )
  const awardsVote = useAwardsTodo()
  const applicationTodo = useApplicationTodo()
  const pickem = usePickemTodo(() => season.value?.id, matches)
  const reschedulesForMe = computed(() =>
    isCaptain.value ? reschedules.value.filter((r) => r.teamId !== teamId.value) : [],
  )

  const standing = computed(() => standings.value.find((r) => r.team_id === teamId.value) ?? null)
  const seasonLine = computed(() => myStats.value.find((r) => r.season_id === season.value?.id) ?? null)

  const steps = computed(() => (season.value ? seasonSteps(season.value, hasPreseason.value) : []))
  const phase = computed(() => (season.value ? getSeasonPhase(season.value, new Date(), hasPreseason.value) : null))
  const milestone = computed(() => (season.value ? nextMilestone(season.value) : null))

  const myDivision = computed(() => myMatches.value.find((m) => m.stage !== 'preseason')?.divisionId ?? null)
  const divisionResults = computed(() =>
    matches.value
      .filter((m) => (m.status === 'confirmed' || m.status === 'forfeit') && m.stage !== 'preseason' && m.counted)
      .filter((m) => !myDivision.value || m.divisionId === myDivision.value)
      .slice(-5)
      .reverse(),
  )

  const todoCount = computed(
    () =>
      invites.value.length +
      esubRequests.value.length +
      reschedulesForMe.value.length +
      toSchedule.value.length +
      toCheckIn.value.length +
      toReport.value.length +
      disputed.value.length +
      (awardsVote.value ? 1 : 0) +
      (applicationTodo.value ? 1 : 0) +
      (pickem.needsBracket.value || pickem.matchesLeft.value ? 1 : 0),
  )

  return {
    auth,
    season,
    scheduleLoading,
    loading,
    isCaptain,
    team,
    nextMatch,
    lastResult,
    invites,
    inviteBusy,
    respondInvite,
    esubRequests,
    reschedulesForMe,
    toSchedule,
    toCheckIn,
    toReport,
    disputed,
    awardsVote,
    applicationTodo,
    pickem,
    todoCount,
    standing,
    seasonLine,
    steps,
    phase,
    milestone,
    divisionResults,
    faPost,
    discordStatus,
  }
}
