import { supabase } from '@/lib/supabase'
import { buildScoutReport, topPlayers, type ScoutMatch, type ScoutReport } from '@/lib/scoutReport'
import type { TeamPlayerStat } from './useStats'

export interface TeamScout extends ScoutReport {
  /** The opponent's best players by K/D. */
  players: TeamPlayerStat[]
}

const SCOUT_COLUMNS =
  'id, status, scheduled_at, home_series, away_series, winner_team_id, forfeit_team_id, double_forfeit, best_of, home:teams!matches_home_team_id_fkey(id, tag, name), away:teams!matches_away_team_id_fkey(id, tag, name), maps:match_maps(map_number, mode_id, map_id, home_score, away_score, winner_team_id, mode:game_modes(name, series_slot), map:maps(name, image_url))'

/** The scouting report on each opponent, from settled matches that count (preseason left out, like every other stat). */
export async function loadScouts(mine: string, opponentIds: string[]): Promise<Record<string, TeamScout>> {
  if (!opponentIds.length) return {}
  const ids = [mine, ...opponentIds].join(',')
  const [matches, roster, ...stats] = await Promise.all([
    supabase
      .from('matches')
      .select(SCOUT_COLUMNS)
      .or(`home_team_id.in.(${ids}),away_team_id.in.(${ids})`)
      .in('status', ['confirmed', 'forfeit'])
      .neq('stage', 'preseason')
      .eq('counted', true),
    supabase.from('team_members').select('user_id').in('team_id', opponentIds).is('left_at', null).eq('is_emergency', false),
    ...opponentIds.map((id) => supabase.rpc('team_player_stats', { p_team_id: id })),
  ])
  const error = matches.error ?? roster.error ?? stats.find((s) => s.error)?.error
  if (error) throw error

  const settled = (matches.data ?? []).map(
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
  const onRoster = new Set((roster.data ?? []).map((r) => r.user_id))
  return Object.fromEntries(
    opponentIds.map((id, i) => [
      id,
      // Generated types mark every column non-null; user_id and avatar_url can be null.
      { ...buildScoutReport(settled, mine, id), players: topPlayers((stats[i]?.data ?? []) as TeamPlayerStat[], onRoster) },
    ]),
  )
}
