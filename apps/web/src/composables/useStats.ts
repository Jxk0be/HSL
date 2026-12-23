import { watchDebounced } from '@vueuse/core'
import { computed, ref, watch, type MaybeRefOrGetter, toValue } from 'vue'
import { supabase } from '@/lib/supabase'
import { useRealtime } from './useRealtime'
import type { Database } from '@/types/database'
import { topBy, type LeaderboardKey, type LeaderboardRow } from '@/lib/leaderboard'
import { EMPTY_BREAKDOWN, type Breakdown } from '@/lib/playerStats'
import { dbErrorMessage } from '@/lib/errors'
import type { RankedDivision } from '@/lib/divisionRanks'
import { EMPTY_RECORDS, type LeagueRecords } from '@/lib/records'
import { useAuthStore } from '@/stores/auth'

export type { LeaderboardKey, LeaderboardRow }

export type StandingRow = Database['public']['Functions']['division_standings']['Returns'][number]
export type PlayerStatRow = Database['public']['Functions']['player_seasons']['Returns'][number]
export type TeamPlayerStat = Database['public']['Functions']['team_player_stats']['Returns'][number]

/**
 * Standings for a division (null = whole league), live-updated. Playoff matches count too, so once
 * one is settled the order is no longer the seeding: `playoffsStarted` hides the "Top 8" line.
 */
export function useStandings(
  seasonId: MaybeRefOrGetter<string | null | undefined>,
  divisionId: MaybeRefOrGetter<string | null | undefined>,
) {
  const rows = ref<StandingRow[]>([])
  const playoffsStarted = ref(false)
  const loading = ref(true)
  async function load() {
    const s = toValue(seasonId)
    if (!s) {
      rows.value = []
      loading.value = false
      return
    }
    const [{ data }, { data: played }] = await Promise.all([
      supabase.rpc('division_standings', { p_season_id: s, p_division_id: toValue(divisionId) ?? undefined }),
      supabase.from('matches').select('id').eq('season_id', s).eq('stage', 'playoff').in('status', ['confirmed', 'forfeit']).limit(1),
    ])
    rows.value = data ?? []
    playoffsStarted.value = Boolean(played?.length)
    loading.value = false
  }
  useRealtime('standings', [{ table: 'matches' }], () => void load(), 1500)
  watch([() => toValue(seasonId), () => toValue(divisionId)], () => {
    loading.value = true
    void load()
  }, { immediate: true })
  return { rows, playoffsStarted, loading, reload: load }
}

/**
 * Every division's own table, top division first, for pages that show them side by side. A season
 * without 2+ divisions gives one table of the whole league with no division on it.
 */
export function useDivisionTables(seasonId: MaybeRefOrGetter<string | null | undefined>) {
  const tables = ref<{ division: { id: string; name: string } | null; rows: StandingRow[] }[]>([])
  const loading = ref(true)
  async function load() {
    const s = toValue(seasonId)
    if (!s) {
      tables.value = []
      loading.value = false
      return
    }
    const { data } = await supabase.from('divisions').select('id, name').eq('season_id', s).order('tier')
    const split = data && data.length >= 2 ? data : [null]
    const loaded = await Promise.all(
      split.map(async (division) => {
        const { data: rows } = await supabase.rpc('division_standings', { p_season_id: s, p_division_id: division?.id })
        return { division, rows: rows ?? [] }
      }),
    )
    // The season changed while this was loading: the newer load fills it in.
    if (toValue(seasonId) !== s) return
    tables.value = loaded
    loading.value = false
  }
  useRealtime('division-tables', [{ table: 'matches' }], () => void load(), 1500)
  watch(() => toValue(seasonId), () => {
    loading.value = true
    void load()
  }, { immediate: true })
  return { tables, loading }
}

/** Divisions of a season (empty = one league table). */
export function useDivisions(seasonId: MaybeRefOrGetter<string | null | undefined>) {
  const divisions = ref<RankedDivision[]>([])
  const loading = ref(true)
  async function load() {
    const s = toValue(seasonId)
    if (!s) {
      loading.value = false
      return
    }
    const { data } = await supabase.from('divisions').select('id, name, tier, min_rank, max_rank').eq('season_id', s).order('tier')
    divisions.value = (data ?? []).map((d) => ({ id: d.id, name: d.name, tier: d.tier, minRank: d.min_rank, maxRank: d.max_rank }))
    loading.value = false
  }
  watch(() => toValue(seasonId), () => {
    loading.value = true
    void load()
  }, { immediate: true })
  /** True when the season has 2+ divisions (Season 2 on): only then do pages show division names, tabs and filters. */
  const multi = computed(() => divisions.value.length >= 2)
  return { divisions, multi, loading }
}

/**
 * The division a per-division page shows, with its pills: yours first, else the top one. `divisionId`
 * is null in a season without 2+ divisions, where the pages show no division at all.
 */
export function useDivisionChoice(seasonId: MaybeRefOrGetter<string | null | undefined>) {
  const { divisions, multi, loading } = useDivisions(seasonId)
  const auth = useAuthStore()
  const picked = ref('')
  watch(() => toValue(seasonId), () => (picked.value = ''))
  const divisionId = computed(() => {
    if (!multi.value) return null
    const known = (id: string | null | undefined) => divisions.value.find((d) => d.id === id)?.id
    return known(picked.value) ?? known(auth.team?.divisionId) ?? divisions.value[0]!.id
  })
  const division = computed({ get: () => divisionId.value ?? '', set: (id: string) => (picked.value = id) })
  const tabs = computed(() => (multi.value ? divisions.value.map((d) => ({ value: d.id, label: d.name })) : []))
  return { division, divisionId, tabs, multi, divisions, loading }
}

/**
 * Every player on a season's leaderboard (season_leaderboard(): anyone with caster stats in a
 * confirmed match, playoffs included), live-updated as results confirm.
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
    // Generated types mark every column non-null; user_id and the team can be null.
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

export type HiddenPlayer = Database['public']['Functions']['leaderboard_hidden_list']['Returns'][number]

/**
 * Admin and Staff: players hidden from the leaderboards (every season and player of the week),
 * plus hide/unhide. Pass `enabled` false for everyone else so nothing is fetched.
 */
export function useLeaderboardHiding(enabled: MaybeRefOrGetter<boolean>) {
  const hidden = ref<HiddenPlayer[]>([])
  const loading = ref(false)
  async function load() {
    if (!toValue(enabled)) {
      hidden.value = []
      return
    }
    loading.value = true
    const { data } = await supabase.rpc('leaderboard_hidden_list')
    hidden.value = data ?? []
    loading.value = false
  }
  watch(() => toValue(enabled), () => void load(), { immediate: true })
  async function hide(playerKey: string, reason: string): Promise<{ ok: true } | { ok: false; message: string }> {
    const { error } = await supabase.rpc('admin_hide_from_leaderboard', { p_player_key: playerKey, p_reason: reason })
    if (error) return { ok: false, message: dbErrorMessage(error) }
    await load()
    return { ok: true }
  }
  async function unhide(playerKey: string): Promise<{ ok: true } | { ok: false; message: string }> {
    const { error } = await supabase.rpc('admin_unhide_from_leaderboard', { p_player_key: playerKey })
    if (error) return { ok: false, message: dbErrorMessage(error) }
    await load()
    return { ok: true }
  }
  return { hidden, loading, hide, unhide, reload: load }
}

/** Top players for each stat (no minimum maps). */
export function useLeaderboards(seasonId: MaybeRefOrGetter<string | null | undefined>, limit = 10) {
  const { rows, loading } = useSeasonLeaderboard(seasonId)
  const boards = computed<Record<LeaderboardKey, LeaderboardRow[]>>(() => ({
    kd: topBy(rows.value, 'kd', limit),
    kills: topBy(rows.value, 'kills', limit),
    win_pct: topBy(rows.value, 'win_pct', limit),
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

/**
 * One player's season lines (all their seasons, newest first, playoffs included). `history` lists
 * every match, with the bracket slot of playoff ones.
 */
export function usePlayerStats(userId: MaybeRefOrGetter<string | null | undefined>) {
  const rows = ref<PlayerStatRow[]>([])
  const history = ref<{
    matchId: string
    scheduledAt: string
    opponent: string
    won: boolean | null
    kills: number
    deaths: number
    maps: number
    playoff: boolean
    bracketSlot: string | null
  }[]>([])
  const loading = ref(true)
  async function load() {
    const id = toValue(userId)
    if (!id) {
      loading.value = false
      return
    }
    const [{ data: stats }, { data: matches }] = await Promise.all([
      supabase.rpc('player_seasons', { p_user_id: id }),
      supabase.rpc('player_match_history', { p_user_id: id }),
    ])
    rows.value = stats ?? []
    history.value = (matches ?? []).map((m) => ({
      matchId: m.match_id,
      scheduledAt: m.scheduled_at,
      opponent: m.opponent ?? 'Opponent',
      won: m.won,
      kills: m.kills,
      deaths: m.deaths,
      maps: m.maps,
      playoff: m.stage === 'playoff',
      // Generated types mark every column non-null; bracket_slot is null outside the playoffs.
      bracketSlot: (m.bracket_slot as string | null) ?? null,
    }))
    loading.value = false
  }
  watch(() => toValue(userId), () => {
    loading.value = true
    void load()
  }, { immediate: true })
  return { rows, history, loading }
}

/** A team's series record for its season, playoffs included (from match_results_v). */
export function useTeamRecord(teamId: MaybeRefOrGetter<string | null | undefined>) {
  const record = ref({ wins: 0, losses: 0, mapsWon: 0, mapsLost: 0 })
  const loading = ref(true)
  async function load() {
    const id = toValue(teamId)
    if (!id) {
      loading.value = false
      return
    }
    const { data } = await supabase.from('match_results_v').select('won, maps_won, maps_lost').eq('team_id', id).neq('stage', 'preseason')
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

/** A team's players from caster stats (team page Stats tab), best K/D first. */
export function useTeamPlayerStats(teamId: MaybeRefOrGetter<string | null | undefined>) {
  const players = ref<TeamPlayerStat[]>([])
  const loading = ref(true)
  async function load() {
    const id = toValue(teamId)
    if (!id) {
      loading.value = false
      return
    }
    const { data } = await supabase.rpc('team_player_stats', { p_team_id: id })
    // Generated types mark every column non-null; user_id and avatar_url can be null.
    players.value = (data ?? []) as TeamPlayerStat[]
    loading.value = false
  }
  useRealtime('team-player-stats', [{ table: 'matches' }], () => void load(), 1500)
  watch(() => toValue(teamId), () => {
    loading.value = true
    void load()
  }, { immediate: true })
  return { players, loading }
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

/** League records (/records): all-time with no season, else one season. */
export function useLeagueRecords(seasonId: MaybeRefOrGetter<string | null | undefined>) {
  const records = ref<LeagueRecords>(EMPTY_RECORDS)
  const loading = ref(true)
  const failed = ref(false)
  async function load() {
    const { data, error } = await supabase.rpc('league_records', { p_season_id: toValue(seasonId) ?? undefined })
    failed.value = Boolean(error)
    records.value = error ? EMPTY_RECORDS : { ...EMPTY_RECORDS, ...(data as unknown as LeagueRecords | null) }
    loading.value = false
  }
  useRealtime('league-records', [{ table: 'matches' }], () => void load(), 3000)
  watch(() => toValue(seasonId), () => {
    loading.value = true
    void load()
  }, { immediate: true })
  return { records, loading, failed }
}
