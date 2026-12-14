import { ref, shallowRef, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { supabase } from '@/lib/supabase'
import { replayUrl, reviewMatches } from '@/lib/vodReview'
import { loadCasters, toWatchMatch, WATCH_COLUMNS, type WatchMatch } from './useBroadcasts'
import { MATCH_SELECT, toMatchCard, type MatchCardData, type MatchTeam } from './useMatches'
import { loadScouts, type TeamScout } from './useScoutReport'
import { useRealtime } from './useRealtime'

/** Every replay of these teams' matches, newest first. Teams belong to one season, so this is that season's. */
async function loadReplays(teamIds: string[]): Promise<WatchMatch[]> {
  if (!teamIds.length) return []
  const ids = teamIds.join(',')
  const { data, error } = await supabase
    .from('matches')
    .select(`broadcast_live, broadcast_url, ${WATCH_COLUMNS}` as const)
    .or(`home_team_id.in.(${ids}),away_team_id.in.(${ids})`)
    .or('vod_url.not.is.null,broadcast_url.not.is.null')
    .neq('status', 'cancelled')
    .order('scheduled_at', { ascending: false })
  if (error) throw error
  const rows = data.flatMap((m) => {
    const url = replayUrl({ vodUrl: m.vod_url, broadcastUrl: m.broadcast_url, live: m.broadcast_live })
    return url ? [{ ...m, vod_url: url }] : []
  })
  const casters = await loadCasters(rows.map((m) => m.id))
  return rows.map((m) => toWatchMatch(m, casters))
}

const replaysOf = (replays: WatchMatch[], teamId: string) => replays.filter((r) => r.home.id === teamId || r.away.id === teamId)

/** Shared load/reload plumbing: the newest request wins, and a failed read is told apart from "no VODs". */
function useLoaded<T>(empty: T, key: () => string | null, fetch: (id: string) => Promise<T>) {
  const data = shallowRef<T>(empty)
  const loading = ref(true)
  const failed = ref(false)
  let run = 0

  async function load() {
    const mine = ++run
    const id = key()
    try {
      const next = id ? await fetch(id) : empty
      if (mine !== run) return
      data.value = next
      failed.value = false
    } catch {
      if (mine !== run) return
      failed.value = true
    }
    loading.value = false
  }

  useRealtime('vod-review', [{ table: 'matches' }], () => void load())
  watch(
    key,
    () => {
      loading.value = true
      void load()
    },
    { immediate: true },
  )
  return { data, loading, failed, reload: load }
}

/** One opponent's replays and scouting report (the match page's VOD review), seen from team `mine`. */
export function useOpponentReview(mine: MaybeRefOrGetter<string>, opponentId: MaybeRefOrGetter<string>) {
  const { data, ...rest } = useLoaded<{ replays: WatchMatch[]; scout: TeamScout } | null>(
    null,
    () => `${toValue(mine)},${toValue(opponentId)}`,
    async () => {
      const id = toValue(opponentId)
      const [replays, scouts] = await Promise.all([loadReplays([id]), loadScouts(toValue(mine), [id])])
      return { replays, scout: scouts[id]! }
    },
  )
  return { review: data, ...rest }
}

export interface ReviewOpponent {
  match: MatchCardData
  opponent: MatchTeam
  replays: WatchMatch[]
  scout: TeamScout
}

/** The opponents a team still has to play this week, each with their replays and a scouting report. */
export function useVodReview(teamId: MaybeRefOrGetter<string | null | undefined>) {
  const { data: opponents, ...rest } = useLoaded<ReviewOpponent[]>([], () => toValue(teamId) ?? null, async (id) => {
    const { data, error } = await supabase
      .from('matches')
      .select(MATCH_SELECT)
      .or(`home_team_id.eq.${id},away_team_id.eq.${id}`)
      .in('status', ['scheduled', 'checkin_open'])
      .order('scheduled_at')
    if (error) throw error
    const next = reviewMatches((data as unknown as Parameters<typeof toMatchCard>[0][]).map(toMatchCard)).map((match) => ({
      match,
      opponent: match.home.id === id ? match.away : match.home,
    }))
    const opponentIds = [...new Set(next.map((n) => n.opponent.id))]
    const [replays, scouts] = await Promise.all([loadReplays(opponentIds), loadScouts(id, opponentIds)])
    return next.map((n) => ({ ...n, replays: replaysOf(replays, n.opponent.id), scout: scouts[n.opponent.id]! }))
  })
  return { opponents, ...rest }
}
