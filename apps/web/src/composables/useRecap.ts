import { ref, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { supabase } from '@/lib/supabase'
import type { LeaderboardRow } from '@/lib/leaderboard'
import { EMPTY_BREAKDOWN, type Breakdown } from '@/lib/playerStats'
import { playerRanks, playerRecap, teamRecap, type PlayerSeasonLine, type RecapHighlight, type RecapTile, type StandingLine } from '@/lib/recap'
import type { WeekLine } from '@/lib/playerStats'

export interface RecapSeason {
  id: string
  name: string
  status: string
  /** The top division's, once the season has ended. */
  championTeamId: string | null
}

async function loadSeason(id: string): Promise<RecapSeason | null> {
  const { data, error } = await supabase.from('seasons').select('id, name, status, champion_team_id').eq('id', id).maybeSingle()
  if (error) throw error
  return data ? { id: data.id, name: data.name, status: data.status, championTeamId: data.champion_team_id } : null
}
const isRunning = (s: RecapSeason) => ['signups', 'regular', 'playoffs'].includes(s.status)

/** Every final's winner (one per division), also before Admins end the season. */
async function loadChampions(s: RecapSeason): Promise<string[]> {
  const { data } = await supabase.from('matches').select('winner_team_id').eq('season_id', s.id).eq('bracket_slot', 'F').in('status', ['confirmed', 'forfeit'])
  return [s.championTeamId, ...(data ?? []).map((m) => m.winner_team_id)].filter((id): id is string => !!id)
}

async function standings(seasonId: string) {
  const { data, error } = await supabase.rpc('division_standings', { p_season_id: seasonId })
  if (error) throw error
  return data ?? []
}

export interface PlayerRecap {
  season: RecapSeason
  running: boolean
  champion: boolean
  team: { id: string; name: string; tag: string } | null
  tiles: RecapTile[]
  highlights: RecapHighlight[]
  weeks: WeekLine[]
}

/** One player's season (regular season stats; playoffs as their own highlight). Null = didn't play. */
export function usePlayerRecap(seasonId: MaybeRefOrGetter<string | null>, userId: MaybeRefOrGetter<string | null>) {
  const recap = ref<PlayerRecap | null>(null)
  const loading = ref(true)
  const failed = ref(false)
  async function load() {
    const sid = toValue(seasonId)
    const uid = toValue(userId)
    recap.value = null
    failed.value = false
    if (!sid || !uid) {
      loading.value = false
      return
    }
    try {
      const season = await loadSeason(sid)
      if (!season) return
      const [regular, playoff, bd, board, table, champions] = await Promise.all([
        supabase.rpc('player_seasons', { p_user_id: uid }),
        supabase.rpc('player_seasons', { p_user_id: uid, p_stage: 'playoff' }),
        supabase.rpc('player_breakdown', { p_user_id: uid, p_season_id: sid }),
        supabase.rpc('season_leaderboard', { p_season_id: sid }),
        standings(sid),
        loadChampions(season),
      ])
      const error = regular.error ?? playoff.error ?? bd.error ?? board.error
      if (error) throw error
      const line = (regular.data ?? []).find((r) => r.season_id === sid) as PlayerSeasonLine | undefined
      if (!line || line.maps_played === 0) return
      const breakdown = (bd.data as unknown as Breakdown | null) ?? EMPTY_BREAKDOWN
      const rows = (board.data ?? []) as unknown as LeaderboardRow[]
      const standing = (table.find((r) => r.team_id === line.team_id) as StandingLine | undefined) ?? null
      const champion = Boolean(line.team_id && champions.includes(line.team_id))
      const running = isRunning(season)
      recap.value = {
        season,
        running,
        champion,
        team: line.team_id ? { id: line.team_id, name: line.team_name ?? '', tag: line.team_tag ?? '' } : null,
        weeks: breakdown.weeks,
        ...playerRecap({
          line,
          breakdown,
          ranks: playerRanks(rows, uid),
          standing,
          champion,
          running,
          playoff: ((playoff.data ?? []).find((r) => r.season_id === sid) as PlayerSeasonLine | undefined) ?? null,
        }),
      }
    } catch {
      failed.value = true
    } finally {
      loading.value = false
    }
  }
  watch([() => toValue(seasonId), () => toValue(userId)], () => {
    loading.value = true
    void load()
  }, { immediate: true })
  return { recap, loading, failed }
}

export interface TeamRecapData {
  season: RecapSeason
  running: boolean
  champion: boolean
  team: { id: string; name: string; tag: string; logoUrl: string | null; bannerUrl: string | null }
  tiles: RecapTile[]
  highlights: RecapHighlight[]
  last5: string[]
  players: { key: string; userId: string | null; name: string; avatarUrl: string | null; maps: number; kills: number; deaths: number }[]
}

/** One team's season. `maps` is the team's map records (from useTeamMapRecords). */
export function useTeamRecap(
  teamId: MaybeRefOrGetter<string | null>,
  maps: MaybeRefOrGetter<{ name: string; mode: string; wins: number; losses: number }[]>,
) {
  const recap = ref<TeamRecapData | null>(null)
  const loading = ref(true)
  const failed = ref(false)
  async function load() {
    const tid = toValue(teamId)
    recap.value = null
    failed.value = false
    if (!tid) {
      loading.value = false
      return
    }
    try {
      const { data: t, error } = await supabase.from('teams').select('id, name, tag, logo_url, banner_url, season_id').eq('id', tid).maybeSingle()
      if (error) throw error
      if (!t) return
      const season = await loadSeason(t.season_id)
      if (!season) return
      const [table, stats, champions] = await Promise.all([
        standings(season.id),
        supabase.rpc('team_player_stats', { p_team_id: tid }),
        loadChampions(season),
      ])
      if (stats.error) throw stats.error
      const row = table.find((r) => r.team_id === tid) ?? null
      const players = (stats.data ?? []).map((p) => ({
        key: p.player_key,
        // Generated types mark every column non-null; user_id and avatar_url can be null.
        userId: (p.user_id as string | null) ?? null,
        name: p.name,
        avatarUrl: (p.avatar_url as string | null) ?? null,
        maps: p.maps_played,
        kills: p.kills,
        deaths: p.deaths,
      }))
      const champion = champions.includes(tid)
      const running = isRunning(season)
      recap.value = {
        season,
        running,
        champion,
        team: { id: t.id, name: t.name, tag: t.tag, logoUrl: t.logo_url, bannerUrl: t.banner_url },
        last5: row?.last5 ?? [],
        players,
        ...teamRecap({
          standing: row ? { ...row, last5: row.last5 ?? [] } : null,
          teams: table.length,
          champion,
          running,
          players,
          maps: toValue(maps),
        }),
      }
    } catch {
      failed.value = true
    } finally {
      loading.value = false
    }
  }
  watch([() => toValue(teamId), () => toValue(maps)], () => {
    loading.value = true
    void load()
  }, { immediate: true })
  return { recap, loading, failed }
}
