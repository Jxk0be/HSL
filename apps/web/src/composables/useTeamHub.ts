import { computed, type MaybeRefOrGetter } from 'vue'
import { useAuthStore } from '@/stores/auth'
import { useDivisionTables } from './useStats'
import { useMyRecruitInterest, useRecruitBoard } from './useRecruiting'
import { useToast } from './useToast'

export interface TeamRecord {
  /** Place in the team's own division. */
  rank: number
  wins: number
  losses: number
  /** Newest first. */
  last5: string[]
}

/** Records, recruiting posts and the "Interested" action for team cards in a season. */
export function useTeamHub(seasonId: MaybeRefOrGetter<string | null | undefined>) {
  const auth = useAuthStore()
  const toast = useToast()
  const { tables, loading: standingsLoading } = useDivisionTables(seasonId)
  const { posts, loading: postsLoading } = useRecruitBoard()
  const { postIds, busy, loading: interestLoading, interested } = useMyRecruitInterest(() => auth.user?.id)
  const loading = computed(() => standingsLoading.value || postsLoading.value || interestLoading.value)

  const records = computed(() => new Map<string, TeamRecord>(
    tables.value
      .flatMap((t) => t.rows)
      .filter((r) => r.played > 0)
      .map((r) => [r.team_id, { rank: r.rank, wins: r.wins, losses: r.losses, last5: r.last5 }]),
  ))
  const postByTeam = computed(() => new Map(posts.value.map((p) => [p.teamId, p.postId])))
  /** Players without a team can say they're interested (the database re-checks everything). */
  const canInterest = computed(() => auth.isSignedIn && auth.canPlay && !auth.team)

  async function interest(postId: string) {
    const r = await interested(postId)
    if (!r.ok) toast.error(r.message ?? 'Could not send that.')
    else toast.success('The captains have been told you are interested.')
  }

  return { records, postByTeam, canInterest, interestedIds: postIds, busyPost: busy, loading, interest }
}
