import { ref, shallowRef, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { supabase } from '@/lib/supabase'
import { minMapsToRank, type LeaderboardRow } from '@/lib/leaderboard'
import type { PlayerFacts } from '@/lib/playerDirectory'

/** Ids per request, so a long list never makes a web address too long. */
const CHUNK = 100

async function loadRanksAndLevels(ids: string[]) {
  const chunks = Array.from({ length: Math.ceil(ids.length / CHUNK) }, (_, i) => ids.slice(i * CHUNK, (i + 1) * CHUNK))
  const [ranks, levels] = await Promise.all([
    Promise.all(chunks.map((c) => supabase.from('profiles').select('id, cod_rank').in('id', c))),
    Promise.all(chunks.map((c) => supabase.from('player_progress').select('user_id, level').in('user_id', c))),
  ])
  return { ranks: ranks.flatMap((r) => r.data ?? []), levels: levels.flatMap((r) => r.data ?? []) }
}

/**
 * Rank, level and this season's K/D for a list of players. Anything that can't be read is simply
 * left out: the list itself still works.
 */
export function usePlayerFacts(userIds: MaybeRefOrGetter<string[]>) {
  const facts = shallowRef<ReadonlyMap<string, PlayerFacts>>(new Map())
  /** Maps needed before a K/D is ranked (the leaderboard's bar). */
  const minMaps = ref(1)
  const loading = ref(true)
  let season: Promise<LeaderboardRow[]> | null = null
  let run = 0

  async function loadSeason(): Promise<LeaderboardRow[]> {
    const { data: s } = await supabase.from('seasons').select('id').in('status', ['signups', 'regular', 'playoffs']).maybeSingle()
    if (!s) return []
    const { data } = await supabase.rpc('season_leaderboard', { p_season_id: s.id })
    return (data ?? []) as LeaderboardRow[]
  }

  watch(
    () => toValue(userIds),
    async (ids) => {
      const mine = ++run
      loading.value = true
      const [board, { ranks, levels }] = await Promise.all([(season ??= loadSeason()), loadRanksAndLevels(ids)])
      if (mine !== run) return
      minMaps.value = minMapsToRank(board)
      const rankOf = new Map(ranks.map((r) => [r.id, r.cod_rank]))
      const levelOf = new Map(levels.map((r) => [r.user_id, r.level]))
      const statOf = new Map(board.map((r) => [r.user_id, r]))
      facts.value = new Map(
        ids.map((id) => {
          const s = statOf.get(id)
          return [id, { rank: rankOf.get(id) ?? null, level: levelOf.get(id) ?? 1, season: s ? { kd: s.kd, maps: s.maps_played } : null }]
        }),
      )
      loading.value = false
    },
    { immediate: true },
  )
  return { facts, minMaps, loading }
}
