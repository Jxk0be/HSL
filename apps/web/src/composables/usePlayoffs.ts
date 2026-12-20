import { computed, effectScope, ref, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { useIntervalFn } from '@vueuse/core'
import { playoffCountdown } from '@/lib/bracket'
import { supabase } from '@/lib/supabase'
import { useRealtime } from './useRealtime'
import type { BracketMatchIn, BracketTeam, PlayoffTimes } from '@/lib/bracket'

export interface PlayoffSeason {
  id: string
  name: string
  status: string
  playoffTeams: number
}

/** The season the Playoffs page shows: the running one, else the most recent. */
export function usePlayoffSeason() {
  const season = ref<PlayoffSeason | null>(null)
  const loading = ref(true)
  async function load() {
    const { data } = await supabase
      .from('seasons')
      .select('id, name, status, playoff_teams, starts_on')
      .neq('status', 'draft')
      .order('starts_on', { ascending: false })
      .limit(5)
    const rows = data ?? []
    const pick = rows.find((s) => ['signups', 'regular', 'playoffs'].includes(s.status)) ?? rows[0] ?? null
    season.value = pick ? { id: pick.id, name: pick.name, status: pick.status, playoffTeams: pick.playoff_teams } : null
    loading.value = false
  }
  void load()
  return { season, loading }
}

export interface PlayoffBracketData {
  /** Teams in seed order (seed 1 first). */
  seeds: BracketTeam[]
  /** When round 1 starts and the time it must start by. */
  times: PlayoffTimes
  createdAt: string
}

type TeamRow = { id: string; tag: string; name: string; logo_url: string | null }
const team = (t: TeamRow): BracketTeam => ({ id: t.id, tag: t.tag, name: t.name, logoUrl: t.logo_url })

/**
 * A season's single-elimination bracket: its seeds and start times (null until it exists) and its
 * matches. With 2+ divisions each has its own: pass the division (null = a season without them).
 */
export function usePlayoffBracket(seasonId: MaybeRefOrGetter<string | null | undefined>, divisionId: MaybeRefOrGetter<string | null> = null) {
  const brackets = ref<(PlayoffBracketData & { divisionId: string | null })[]>([])
  const allMatches = ref<(BracketMatchIn & { divisionId: string | null })[]>([])
  const inDivision = <T extends { divisionId: string | null }>(rows: T[]) => {
    const d = toValue(divisionId)
    return d ? rows.filter((r) => r.divisionId === d) : rows
  }
  const bracket = computed<PlayoffBracketData | null>(() => inDivision(brackets.value)[0] ?? null)
  const matches = computed<BracketMatchIn[]>(() => inDivision(allMatches.value))
  /** Regular-season matches still without a result: the bracket builds itself when this hits 0. */
  const regularLeft = ref<number | null>(null)
  const loading = ref(true)
  const error = ref<string | null>(null)

  async function load() {
    const s = toValue(seasonId)
    if (!s) {
      brackets.value = []
      allMatches.value = []
      loading.value = false
      return
    }
    const d = toValue(divisionId)
    const [b, m, left] = await Promise.all([
      supabase.from('playoff_brackets').select('division_id, seeds, deadlines, created_at').eq('season_id', s),
      supabase
        .from('matches')
        .select(
          'id, division_id, bracket_slot, scheduled_at, time_tbd, play_by, status, best_of, home_series, away_series, winner_team_id, forfeit_team_id, ' +
            'home:teams!matches_home_team_id_fkey(id, tag, name, logo_url), away:teams!matches_away_team_id_fkey(id, tag, name, logo_url)',
        )
        .eq('season_id', s)
        .eq('stage', 'playoff')
        .not('bracket_slot', 'is', null),
      supabase.rpc('regular_matches_left', d ? { p_season_id: s, p_division_id: d } : { p_season_id: s }),
    ])
    if (s !== toValue(seasonId) || d !== toValue(divisionId)) return
    regularLeft.value = left.data ?? null
    error.value = b.error?.message ?? m.error?.message ?? null
    type Row = {
      id: string
      division_id: string | null
      bracket_slot: string | null
      play_by: string | null
      scheduled_at: string
      time_tbd: boolean
      status: string
      best_of: number
      home_series: number | null
      away_series: number | null
      winner_team_id: string | null
      forfeit_team_id: string | null
      home: TeamRow
      away: TeamRow
    }
    allMatches.value = ((m.data ?? []) as unknown as Row[]).map((r) => ({
      id: r.id,
      divisionId: r.division_id,
      slot: r.bracket_slot,
      playBy: r.play_by,
      scheduledAt: r.scheduled_at,
      timeTbd: r.time_tbd,
      status: r.status,
      bestOf: r.best_of,
      home: team(r.home),
      away: team(r.away),
      homeSeries: r.home_series,
      awaySeries: r.away_series,
      winnerTeamId: r.winner_team_id,
      forfeitTeamId: r.forfeit_team_id,
    }))
    const rows = b.data ?? []
    if (rows.length) {
      const { data: teams } = await supabase.from('teams').select('id, tag, name, logo_url').in('id', rows.flatMap((r) => r.seeds))
      const byId = new Map((teams ?? []).map((t) => [t.id, team(t)]))
      brackets.value = rows.map((r) => ({
        divisionId: r.division_id,
        seeds: r.seeds.flatMap((id) => (byId.has(id) ? [byId.get(id)!] : [])),
        times: (r.deadlines ?? {}) as PlayoffTimes,
        createdAt: r.created_at,
      }))
    } else {
      brackets.value = []
    }
    loading.value = false
  }

  useRealtime('playoffs', [{ table: 'matches' }], () => void load(), 1500)
  watch(
    () => toValue(seasonId),
    () => {
      loading.value = true
      void load()
    },
    { immediate: true },
  )
  // Every division is already here; only its matches left to play are read again.
  watch(() => toValue(divisionId), () => void load())
  return { bracket, matches, regularLeft, loading, error, reload: load }
}

/**
 * Admins. The bracket builds itself once every regular-season match is settled (the standings' top
 * 8); `generate` with `replace` only starts over with other seeds while nothing is played.
 * `setNight` changes the playoff night (and the quarterfinals' time while none has started).
 */
export function usePlayoffSetup() {
  const busy = ref(false)
  async function generate(seasonId: string, seeds: string[], times: Required<PlayoffTimes>, replace = false) {
    busy.value = true
    const { data, error } = await supabase.rpc('playoff_generate', {
      p_season_id: seasonId,
      p_seeds: seeds,
      p_deadlines: { ...times },
      p_replace: replace,
    })
    busy.value = false
    return error ? { ok: false as const, message: error.message } : { ok: true as const, created: data ?? 0 }
  }
  async function setNight(seasonId: string, times: Required<PlayoffTimes>) {
    busy.value = true
    const { error } = await supabase.rpc('admin_set_playoff_night', { p_season_id: seasonId, p_start: times.start, p_start_by: times.start_by })
    busy.value = false
    return error ? { ok: false as const, message: error.message } : { ok: true as const }
  }
  return { busy, generate, setNight }
}

// One shared read and one realtime channel for the whole app (the nav's Playoffs button).
const navPlayoffs = ref<{ start: string | null; decided: boolean } | null>(null)
let navStarted = false

async function loadNav() {
  const { data, error } = await supabase
    .from('playoff_brackets')
    .select('season_id, deadlines, season:seasons!playoff_brackets_season_id_fkey!inner(status)')
    .in('season.status', ['regular', 'playoffs'])
  if (error) return // keep what's shown
  // One per division, all on the same night.
  const first = data[0]
  if (!first) {
    navPlayoffs.value = null
    return
  }
  const { data: final } = await supabase
    .from('matches')
    .select('id')
    .eq('season_id', first.season_id)
    .eq('bracket_slot', 'F')
    .in('status', ['confirmed', 'forfeit'])
  navPlayoffs.value = { start: ((first.deadlines ?? {}) as PlayoffTimes).start ?? null, decided: (final?.length ?? 0) >= data.length }
}

/** Whether the running season has a bracket (the nav shows Playoffs only then) and its short status. */
export function usePlayoffNav() {
  if (!navStarted) {
    navStarted = true
    // Detached scope: the subscription lives as long as the app, not the first component.
    effectScope(true).run(() => useRealtime('playoff-nav', [{ table: 'matches' }], () => void loadNav(), 1500))
    void loadNav()
  }
  const now = ref(new Date())
  useIntervalFn(() => (now.value = new Date()), 30_000)
  return {
    show: computed(() => navPlayoffs.value !== null),
    status: computed(() => playoffCountdown(navPlayoffs.value?.start, navPlayoffs.value?.decided ?? false, now.value)),
  }
}
