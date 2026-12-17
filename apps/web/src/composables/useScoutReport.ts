import { ref, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { supabase } from '@/lib/supabase'
import { buildScoutReport, topPlayers, type ScoutMatch, type ScoutMode, type ScoutReport } from '@/lib/scoutReport'
import { useRealtime } from './useRealtime'
import type { TeamPlayerStat } from './useStats'
import { buildMatchPreview, type MatchPreview } from '@/lib/matchPreview'

export interface TeamScout extends ScoutReport {
  /** The opponent's best players by K/D. */
  players: TeamPlayerStat[]
}

const SCOUT_COLUMNS =
  'id, status, scheduled_at, home_series, away_series, winner_team_id, forfeit_team_id, double_forfeit, best_of, home:teams!matches_home_team_id_fkey(id, tag, name), away:teams!matches_away_team_id_fkey(id, tag, name), maps:match_maps(map_number, mode_id, map_id, home_score, away_score, winner_team_id, mode:game_modes(name, series_slot), map:maps(name, image_url))'

/** Every settled match of these teams that counts (preseason left out, like every other stat). */
async function settledMatches(teamIds: string[]): Promise<ScoutMatch[]> {
  const ids = teamIds.join(',')
  const { data, error } = await supabase
    .from('matches')
    .select(SCOUT_COLUMNS)
    .or(`home_team_id.in.(${ids}),away_team_id.in.(${ids})`)
    .in('status', ['confirmed', 'forfeit'])
    .neq('stage', 'preseason')
    .eq('counted', true)
  if (error) throw error
  return (data ?? []).map(
    (m): ScoutMatch => ({
      id: m.id,
      status: m.status,
      scheduledAt: m.scheduled_at,
      home: m.home,
      away: m.away,
      homeSeries: m.home_series,
      awaySeries: m.away_series,
      winnerTeamId: m.winner_team_id,
      forfeitTeamId: m.forfeit_team_id,
      doubleForfeit: m.double_forfeit,
      bestOf: m.best_of,
      maps: m.maps.flatMap((x) =>
        x.mode && x.map && x.mode_id && x.map_id
          ? [{
              number: x.map_number,
              modeId: x.mode_id,
              mode: x.mode.name,
              modeSlot: x.mode.series_slot,
              mapId: x.map_id,
              map: x.map.name,
              mapImageUrl: x.map.image_url,
              homeScore: x.home_score,
              awayScore: x.away_score,
              winnerTeamId: x.winner_team_id,
            }]
          : [],
      ),
    }),
  )
}

/** A team's own record per mode and map (team page), live-updated; empty when it can't be read. */
export function useTeamMapRecords(teamId: MaybeRefOrGetter<string | null | undefined>) {
  const modes = ref<ScoutMode[]>([])
  const loading = ref(true)
  async function load() {
    const id = toValue(teamId)
    try {
      // One team only, so there is no "mine" side.
      modes.value = id ? buildScoutReport(await settledMatches([id]), '', id).modes : []
    } catch {
      modes.value = []
    }
    loading.value = false
  }
  useRealtime('team-map-records', [{ table: 'matches' }], () => void load(), 1500)
  watch(() => toValue(teamId), () => {
    loading.value = true
    void load()
  }, { immediate: true })
  return { modes, loading }
}

/** The scouting report on each opponent. */
export async function loadScouts(mine: string, opponentIds: string[]): Promise<Record<string, TeamScout>> {
  if (!opponentIds.length) return {}
  const [settled, roster, ...stats] = await Promise.all([
    settledMatches([mine, ...opponentIds]),
    supabase.from('team_members').select('user_id').in('team_id', opponentIds).is('left_at', null).eq('is_emergency', false),
    ...opponentIds.map((id) => supabase.rpc('team_player_stats', { p_team_id: id })),
  ])
  const error = roster.error ?? stats.find((s) => s.error)?.error
  if (error) throw error

  const onRoster = new Set((roster.data ?? []).map((r) => r.user_id))
  return Object.fromEntries(
    opponentIds.map((id, i) => [
      id,
      // Generated types mark every column non-null; user_id and avatar_url can be null.
      { ...buildScoutReport(settled, mine, id), players: topPlayers((stats[i]?.data ?? []) as TeamPlayerStat[], onRoster) },
    ]),
  )
}

/**
 * The public preview of an upcoming match: both teams' standings, best players, mode records, last
 * meeting and a few talking points. Read once per match (it's for a page that's about to be played).
 */
export function useMatchPreview(match: MaybeRefOrGetter<{ id: string; seasonId: string; home: { id: string; tag: string }; away: { id: string; tag: string } } | null>) {
  const preview = ref<MatchPreview | null>(null)
  const loading = ref(true)
  const failed = ref(false)
  async function load() {
    const m = toValue(match)
    if (!m) {
      preview.value = null
      loading.value = false
      return
    }
    try {
      const teamIds = [m.home.id, m.away.id]
      const [settled, roster, standings, homeStats, awayStats] = await Promise.all([
        settledMatches(teamIds),
        supabase.from('team_members').select('user_id').in('team_id', teamIds).is('left_at', null).eq('is_emergency', false),
        supabase.rpc('division_standings', { p_season_id: m.seasonId }),
        supabase.rpc('team_player_stats', { p_team_id: m.home.id }),
        supabase.rpc('team_player_stats', { p_team_id: m.away.id }),
      ])
      const error = roster.error ?? standings.error ?? homeStats.error ?? awayStats.error
      if (error) throw error
      const rows = Object.fromEntries(
        (standings.data ?? []).map((r) => [r.team_id, { rank: r.rank, wins: r.wins, losses: r.losses, winPct: r.win_pct, mapDiff: r.map_diff, last5: r.last5 ?? [] }]),
      )
      preview.value = buildMatchPreview({
        home: m.home,
        away: m.away,
        matches: settled,
        standings: rows,
        // Generated types mark every column non-null; user_id and avatar_url can be null.
        stats: { home: (homeStats.data ?? []) as TeamPlayerStat[], away: (awayStats.data ?? []) as TeamPlayerStat[] },
        roster: new Set((roster.data ?? []).map((r) => r.user_id)),
      })
      failed.value = false
    } catch {
      failed.value = true
      preview.value = null
    }
    loading.value = false
  }
  watch(() => toValue(match)?.id, () => {
    loading.value = true
    void load()
  }, { immediate: true })
  return { preview, loading, failed }
}
