import { watchDebounced } from '@vueuse/core'
import { computed, ref, watch, type MaybeRefOrGetter, toValue } from 'vue'
import { supabase } from '@/lib/supabase'
import { useRealtime } from './useRealtime'
import type { Database } from '@/types/database'
import { topBy, type LeaderboardKey, type LeaderboardRow } from '@/lib/leaderboard'
import { EMPTY_BREAKDOWN, type Breakdown } from '@/lib/playerStats'

export type { LeaderboardKey, LeaderboardRow }

export type StandingRow = Database['public']['Functions']['division_standings']['Returns'][number]
export type PlayerStatRow = Database['public']['Views']['player_season_stats_v']['Row']

/** Standings for a division (null = whole league), live-updated. */
export function useStandings(
  seasonId: MaybeRefOrGetter<string | null | undefined>,
  divisionId: MaybeRefOrGetter<string | null | undefined>,
) {
  const rows = ref<StandingRow[]>([])
  const loading = ref(true)
  async function load() {
    const s = toValue(seasonId)
    if (!s) {
      rows.value = []
      loading.value = false
      return
    }
    const { data } = await supabase.rpc('division_standings', {
      p_season_id: s,
      p_division_id: toValue(divisionId) ?? undefined,
    })
    rows.value = data ?? []
    loading.value = false
  }
  useRealtime('standings', [{ table: 'matches' }], () => void load(), 1500)
  watch([() => toValue(seasonId), () => toValue(divisionId)], () => {
    loading.value = true
    void load()
  }, { immediate: true })
  return { rows, loading, reload: load }
}

/** Divisions of a season (empty = one league table). */
export function useDivisions(seasonId: MaybeRefOrGetter<string | null | undefined>) {
  const divisions = ref<{ id: string; name: string; tier: number }[]>([])
  const loading = ref(true)
  async function load() {
    const s = toValue(seasonId)
    if (!s) {
      loading.value = false
      return
    }
    const { data } = await supabase.from('divisions').select('id, name, tier').eq('season_id', s).order('tier')
    divisions.value = data ?? []
    loading.value = false
  }
  watch(() => toValue(seasonId), () => {
    loading.value = true
    void load()
  }, { immediate: true })
  return { divisions, loading }
}

/**
 * Every player on a season's leaderboard (season_leaderboard(): anyone with confirmed stats, a
 * confirmed check-in or an admin "incomplete data" flag), live-updated as results confirm.
 */
export function useSeasonLeaderboard(seasonId: MaybeRefOrGetter<string | null | undefined>) {
  const rows = ref<LeaderboardRow[]>([])
  const loading = ref(true)
  const error = ref<string | null>(null)
  async function load() {
    const s = toValue(seasonId)
    if (!s) {
      rows.value = []
      loading.value = false
      return
    }
    const { data, error: err } = await supabase.rpc('season_leaderboard', { p_season_id: s })
    // Generated types mark every column non-null; kd, avg_score and the team can be null.
    rows.value = (data ?? []) as unknown as LeaderboardRow[]
    error.value = err ? 'Could not load the leaderboard.' : null
    loading.value = false
  }
  useRealtime('leaderboard', [{ table: 'matches' }], () => void load(), 1500)
  watch(() => toValue(seasonId), () => {
    loading.value = true
    void load()
  }, { immediate: true })
  return { rows, loading, error, reload: load }
}

/** Top players for each stat (no minimum maps). */
export function useLeaderboards(seasonId: MaybeRefOrGetter<string | null | undefined>, limit = 10) {
  const { rows, loading } = useSeasonLeaderboard(seasonId)
  const boards = computed<Record<LeaderboardKey, LeaderboardRow[]>>(() => ({
    kd: topBy(rows.value, 'kd', limit),
    kills: topBy(rows.value, 'kills', limit),
    avg_score: topBy(rows.value, 'avg_score', limit),
  }))
  return { boards, loading }
}

/** Seasons that have started or are open, newest first (for the season picker). */
export function useLeaderboardSeasons() {
  const seasons = ref<{ id: string; name: string; status: string }[]>([])
  const loading = ref(true)
  async function load() {
    const { data } = await supabase
      .from('seasons')
      .select('id, name, status, created_at')
      .neq('status', 'draft')
      .order('created_at', { ascending: false })
    seasons.value = (data ?? []).map((x) => ({ id: x.id, name: x.name, status: x.status }))
    loading.value = false
  }
  void load()
  return { seasons, loading }
}

/** One player's season line (all their seasons, newest first). */
export function usePlayerStats(userId: MaybeRefOrGetter<string | null | undefined>) {
  const rows = ref<PlayerStatRow[]>([])
  const history = ref<{ matchId: string; scheduledAt: string; opponent: string; won: boolean | null; kills: number; deaths: number; maps: number }[]>([])
  const loading = ref(true)
  async function load() {
    const id = toValue(userId)
    if (!id) {
      loading.value = false
      return
    }
    const [{ data: stats }, { data: lines }] = await Promise.all([
      supabase.from('player_season_stats_v').select('*').eq('user_id', id),
      supabase
        .from('player_map_stats')
        .select(
          'team_id, kills, deaths, map:match_maps!inner(match:matches!inner(id, status, scheduled_at, winner_team_id, home:teams!matches_home_team_id_fkey(id, name), away:teams!matches_away_team_id_fkey(id, name)))',
        )
        .eq('user_id', id),
    ])
    rows.value = stats ?? []
    const byMatch = new Map<string, (typeof history.value)[number]>()
    for (const l of (lines ?? []) as unknown as {
      team_id: string
      kills: number
      deaths: number
      map: { match: { id: string; status: string; scheduled_at: string; winner_team_id: string | null; home: { id: string; name: string }; away: { id: string; name: string } } }
    }[]) {
      const m = l.map.match
      if (m.status !== 'confirmed') continue
      const entry = byMatch.get(m.id) ?? {
        matchId: m.id,
        scheduledAt: m.scheduled_at,
        opponent: m.home.id === l.team_id ? m.away.name : m.home.name,
        won: m.winner_team_id ? m.winner_team_id === l.team_id : null,
        kills: 0,
        deaths: 0,
        maps: 0,
      }
      entry.kills += l.kills
      entry.deaths += l.deaths
      entry.maps += 1
      byMatch.set(m.id, entry)
    }
    history.value = [...byMatch.values()].sort((a, b) => b.scheduledAt.localeCompare(a.scheduledAt))
    loading.value = false
  }
  watch(() => toValue(userId), () => {
    loading.value = true
    void load()
  }, { immediate: true })
  return { rows, history, loading }
}

/** A team's regular-season series record (from match_results_v). */
export function useTeamRecord(teamId: MaybeRefOrGetter<string | null | undefined>) {
  const record = ref({ wins: 0, losses: 0, mapsWon: 0, mapsLost: 0 })
  const loading = ref(true)
  async function load() {
    const id = toValue(teamId)
    if (!id) {
      loading.value = false
      return
    }
    const { data } = await supabase.from('match_results_v').select('won, maps_won, maps_lost').eq('team_id', id).eq('stage', 'regular')
    const rows = data ?? []
    record.value = {
      wins: rows.filter((r) => r.won).length,
      losses: rows.filter((r) => r.won === false).length,
      mapsWon: rows.reduce((s, r) => s + (r.maps_won ?? 0), 0),
      mapsLost: rows.reduce((s, r) => s + (r.maps_lost ?? 0), 0),
    }
    loading.value = false
  }
  useRealtime('team-record', [{ table: 'matches' }], () => void load(), 1500)
  watch(() => toValue(teamId), () => {
    loading.value = true
    void load()
  }, { immediate: true })
  return { record, loading }
}

/** A team's mode records for a season. */
export function useTeamModeRecords(teamId: MaybeRefOrGetter<string | null | undefined>) {
  const records = ref<{ mode: string; wins: number; losses: number }[]>([])
  const loading = ref(true)
  async function load() {
    const id = toValue(teamId)
    if (!id) {
      loading.value = false
      return
    }
    const { data } = await supabase.from('team_mode_records_v').select('mode_name, wins, losses').eq('team_id', id).order('mode_name')
    records.value = (data ?? []).map((r) => ({ mode: r.mode_name ?? 'Mode', wins: r.wins ?? 0, losses: r.losses ?? 0 }))
    loading.value = false
  }
  watch(() => toValue(teamId), () => {
    loading.value = true
    void load()
  }, { immediate: true })
  return { records, loading }
}

// ---- Audit log --------------------------------------------------------------------
export type AuditRow = Database['public']['Views']['audit_log_public']['Row']

export function useAuditLog(pageSize = 30) {
  const rows = ref<AuditRow[]>([])
  const page = ref(0)
  const total = ref(0)
  const loading = ref(true)
  const table = ref<string>('')
  /** Actor name search; 'bot' matches the bot (system) entries. */
  const actor = ref('')
  /** Stored actor_role ('owner' = Admin, 'admin' = Staff, 'caster', 'system' = bot); '' = everyone. */
  const role = ref('')
  async function load() {
    loading.value = true
    let q = supabase.from('audit_log_public').select('*', { count: 'exact' })
    if (table.value) q = q.eq('table_name', table.value)
    if (role.value) q = q.eq('actor_role', role.value)
    const who = actor.value.trim().replace(/[%_,()]/g, '')
    if (/^(hal )?bot$|^system$/i.test(who)) q = q.eq('actor_role', 'system')
    else if (who.length >= 2) q = q.ilike('actor_name', `%${who}%`)
    const { data, count } = await q.order('id', { ascending: false }).range(page.value * pageSize, page.value * pageSize + pageSize - 1)
    rows.value = data ?? []
    total.value = count ?? 0
    loading.value = false
  }
  watch([table, role], () => {
    page.value = 0
    void load()
  })
  watchDebounced(actor, () => {
    page.value = 0
    void load()
  }, { debounce: 300 })
  watch(page, load, { immediate: true })
  return { rows, page, total, table, actor, role, loading, pages: () => Math.max(1, Math.ceil(total.value / pageSize)) }
}

/** The player page breakdown (career, weeks, modes, maps, best match). Null season = career. */
export function usePlayerBreakdown(userId: MaybeRefOrGetter<string | null | undefined>, seasonId: MaybeRefOrGetter<string | null | undefined> = null) {
  const breakdown = ref<Breakdown>(EMPTY_BREAKDOWN)
  const loading = ref(true)
  async function load() {
    const id = toValue(userId)
    if (!id) {
      loading.value = false
      return
    }
    loading.value = true
    const { data } = await supabase.rpc('player_breakdown', { p_user_id: id, p_season_id: toValue(seasonId) ?? undefined })
    breakdown.value = (data as unknown as Breakdown | null) ?? EMPTY_BREAKDOWN
    loading.value = false
  }
  watch([() => toValue(userId), () => toValue(seasonId)], load, { immediate: true })
  return { breakdown, loading, reload: load }
}

export type Champion = Database['public']['Functions']['hall_of_champions']['Returns'][number]

/** Every completed season's champion (newest first). Public. */
export function useHallOfChampions() {
  const champions = ref<Champion[]>([])
  const loading = ref(true)
  async function load() {
    const { data } = await supabase.rpc('hall_of_champions')
    champions.value = data ?? []
    loading.value = false
  }
  void load()
  return { champions, loading }
}

/** CoD ranks for a few players (the podium). cod_rank is public. */
export function usePlayerRanks(userIds: MaybeRefOrGetter<string[]>) {
  const ranks = ref<Record<string, { rank: Database['public']['Enums']['cod_rank'] | null; exceptionAt: string | null }>>({})
  async function load() {
    const ids = toValue(userIds)
    if (!ids.length) {
      ranks.value = {}
      return
    }
    const { data } = await supabase.from('profiles').select('id, cod_rank, rank_exception_at').in('id', ids)
    ranks.value = Object.fromEntries((data ?? []).map((p) => [p.id, { rank: p.cod_rank, exceptionAt: p.rank_exception_at }]))
  }
  watch(() => toValue(userIds).join(','), load, { immediate: true })
  return { ranks }
}

/** Public landing-page counts (players, approved teams, matches played). */
export function useSiteCounts() {
  const counts = ref<{ players: number; teams: number; matches: number } | null>(null)
  const loading = ref(true)
  async function load() {
    const { data } = await supabase.rpc('site_counts')
    const row = data?.[0]
    counts.value = row ? { players: Number(row.players), teams: Number(row.teams), matches: Number(row.matches) } : null
    loading.value = false
  }
  void load()
  return { counts, loading }
}
