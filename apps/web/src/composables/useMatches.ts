import { computed, ref, watch, type MaybeRefOrGetter, toValue } from 'vue'
import { supabase } from '@/lib/supabase'
import { useAuthStore } from '@/stores/auth'
import { firstActiveSeason } from './useActiveSeason'
import { useRealtime } from './useRealtime'
import { playerName } from '@/lib/players'
import type { Database } from '@/types/database'

type MatchStatus = Database['public']['Enums']['match_status']

export interface MatchTeam {
  id: string
  name: string
  tag: string
  logoUrl: string | null
}

export interface MatchCardData {
  id: string
  seasonId: string
  divisionId: string | null
  week: number
  stage: 'regular' | 'playoff' | 'preseason'
  playoffRound: number | null
  status: MatchStatus
  /** The start time; while timeTbd it only holds the deadline. */
  scheduledAt: string
  defaultAt: string
  /** Team-scheduled and the teams haven't agreed on a time yet. */
  timeTbd: boolean
  /** Team-scheduled: the match has to start by this time (rule 6). Null for fixed-time matches. */
  playBy: string | null
  /** The teams have to agree on a time by then (Season 2 on; lib/matchTime.ts). */
  scheduleBy?: string | null
  /** Staff set the time, so only they can change it. */
  timeSetByStaff?: boolean
  home: MatchTeam
  away: MatchTeam
  homeSeries: number | null
  awaySeries: number | null
  winnerTeamId: string | null
  forfeitTeamId: string | null
  /** Both teams forfeited (no time agreed by the deadline): a 0-2 loss each. */
  doubleForfeit: boolean
  /** False: kept as history but left out of standings and stats (e.g. the opponent left the league). */
  counted: boolean
  broadcastLive: boolean
  broadcastUrl: string | null
  /** Who claimed or cast it. */
  broadcastBy: string | null
  /** Replay link added after the cast. */
  vodUrl: string | null
  confirmedAt: string | null
  /** 3, 5 or 7. */
  bestOf: number
  /** Playoff bracket slot (WQF1 … GF2), see lib/bracket.ts; null outside the bracket. */
  bracketSlot: string | null
}

export const MATCH_SELECT =
  'id, season_id, division_id, week, stage, playoff_round, status, scheduled_at, default_at, time_tbd, play_by, schedule_by, time_set_by_staff, home_series, away_series, winner_team_id, forfeit_team_id, double_forfeit, counted, broadcast_live, broadcast_url, broadcast_by, vod_url, confirmed_at, best_of, bracket_slot, home:teams!matches_home_team_id_fkey(id, name, tag, logo_url), away:teams!matches_away_team_id_fkey(id, name, tag, logo_url)'

type MatchRow = {
  id: string
  season_id: string
  division_id: string | null
  week: number
  stage: 'regular' | 'playoff' | 'preseason'
  playoff_round: number | null
  status: MatchStatus
  scheduled_at: string
  default_at: string
  time_tbd: boolean
  play_by: string | null
  schedule_by: string | null
  time_set_by_staff: boolean
  home_series: number | null
  away_series: number | null
  winner_team_id: string | null
  forfeit_team_id: string | null
  double_forfeit: boolean
  counted: boolean
  broadcast_live: boolean
  broadcast_url: string | null
  broadcast_by: string | null
  vod_url: string | null
  confirmed_at: string | null
  best_of: number
  bracket_slot: string | null
  home: { id: string; name: string; tag: string; logo_url: string | null }
  away: { id: string; name: string; tag: string; logo_url: string | null }
}

export function toMatchCard(m: MatchRow): MatchCardData {
  const team = (t: MatchRow['home']): MatchTeam => ({ id: t.id, name: t.name, tag: t.tag, logoUrl: t.logo_url })
  return {
    id: m.id,
    seasonId: m.season_id,
    divisionId: m.division_id,
    week: m.week,
    stage: m.stage,
    playoffRound: m.playoff_round,
    status: m.status,
    scheduledAt: m.scheduled_at,
    defaultAt: m.default_at,
    timeTbd: m.time_tbd,
    playBy: m.play_by,
    scheduleBy: m.schedule_by,
    timeSetByStaff: m.time_set_by_staff,
    home: team(m.home),
    away: team(m.away),
    homeSeries: m.home_series,
    awaySeries: m.away_series,
    winnerTeamId: m.winner_team_id,
    forfeitTeamId: m.forfeit_team_id,
    doubleForfeit: m.double_forfeit,
    counted: m.counted ?? true,
    broadcastLive: m.broadcast_live,
    broadcastUrl: m.broadcast_url,
    broadcastBy: m.broadcast_by,
    vodUrl: m.vod_url,
    confirmedAt: m.confirmed_at,
    bestOf: m.best_of ?? 3,
    bracketSlot: m.bracket_slot ?? null,
  }
}

/** The week to show by default: the week of the next unfinished match, else the last week played. */
export function currentWeek(matches: MatchCardData[], now = Date.now()): number {
  const upcoming = matches
    .filter((m) => m.stage === 'regular' && new Date(m.scheduledAt).getTime() > now - 3 * 3600_000)
    .sort((a, b) => a.scheduledAt.localeCompare(b.scheduledAt))[0]
  if (upcoming) return upcoming.week
  return Math.max(1, ...matches.filter((m) => m.stage === 'regular').map((m) => m.week))
}

/** Every match of a season (the active one by default), live-updated. */
export function useSeasonSchedule(seasonId?: MaybeRefOrGetter<string | null | undefined>) {
  const season = ref<{ id: string; name: string; status: string; regular_weeks: number; starts_on: string | null; timezone: string } | null>(null)
  const matches = ref<MatchCardData[]>([])
  const loading = ref(true)

  async function load(initial = false) {
    const wanted = seasonId === undefined ? undefined : toValue(seasonId)
    if (seasonId !== undefined && !wanted) {
      season.value = null
      matches.value = []
      loading.value = false
      return
    }
    const base = supabase.from('seasons').select('id, name, status, regular_weeks, starts_on, timezone')
    const { data: s } = wanted
      ? await base.eq('id', wanted).maybeSingle()
      : initial
        ? await firstActiveSeason()
        : await base.in('status', ['signups', 'regular', 'playoffs']).maybeSingle()
    season.value = s
    if (s) {
      const { data } = await supabase.from('matches').select(MATCH_SELECT).eq('season_id', s.id).order('scheduled_at')
      matches.value = ((data ?? []) as unknown as MatchRow[]).map(toMatchCard)
    } else {
      matches.value = []
    }
    loading.value = false
  }

  useRealtime('schedule', [{ table: 'matches' }], () => void load())
  if (seasonId === undefined) void load(true)
  else watch(() => toValue(seasonId), () => {
    loading.value = true
    void load()
  }, { immediate: true })
  return { season, matches, loading, reload: () => load() }
}

// ---- Match detail ---------------------------------------------------------------
/** One player's caster stat line on a map (shown once the result is confirmed). */
export interface MapPlayerLine {
  key: string
  /** Null for players who haven't signed in yet (no profile page). */
  userId: string | null
  teamId: string
  name: string
  kills: number
  deaths: number
}
export interface MatchMapDetail {
  id: string
  number: number
  mode: string
  map: string
  /** Admin-uploaded map art (maps.image_url); bundled art is the fallback (lib/mapArt). */
  mapImageUrl: string | null
  homeScore: number | null
  awayScore: number | null
  winnerTeamId: string | null
  players: MapPlayerLine[]
}

export function useMatchDetail(id: MaybeRefOrGetter<string | null | undefined>) {
  const auth = useAuthStore()
  const match = ref<MatchCardData | null>(null)
  const maps = ref<MatchMapDetail[]>([])
  const screenshots = ref<{ path: string; url: string; teamId: string }[]>([])
  const checkins = ref<{ teamId: string; at: string; players: number; names: string[]; source: string }[]>([])
  const dispute = ref<{ status: string; reason: string; resolution: string | null } | null>(null)
  const loading = ref(true)

  async function load() {
    const matchId = toValue(id)
    if (!matchId) return
    const { data } = await supabase.from('matches').select(MATCH_SELECT).eq('id', matchId).maybeSingle()
    match.value = data ? toMatchCard(data as unknown as MatchRow) : null
    if (!match.value) {
      loading.value = false
      return
    }

    const [{ data: mm }, { data: lines }, { data: subs }, { data: ci }, { data: d }] = await Promise.all([
      supabase.from('match_maps').select('id, map_number, home_score, away_score, winner_team_id, mode:game_modes(name), map:maps(name, image_url)').eq('match_id', matchId).order('map_number'),
      // Player stats come from casters and are public once the result is confirmed.
      supabase.rpc('match_caster_stats', { p_match_id: matchId }),
      auth.isSignedIn
        ? supabase.from('report_submissions').select('team_id, screenshot_paths').eq('match_id', matchId)
        : Promise.resolve({ data: [] as { team_id: string; screenshot_paths: string[] }[] }),
      auth.isSignedIn
        ? supabase.from('checkins').select('team_id, checked_in_at, player_ids, source').eq('match_id', matchId)
        : Promise.resolve({ data: [] as { team_id: string; checked_in_at: string; player_ids: string[]; source: string }[] }),
      supabase.from('disputes_public').select('status, reason, resolution').eq('match_id', matchId).order('created_at', { ascending: false }).limit(1),
    ])

    maps.value = ((mm ?? []) as unknown as {
      id: string
      map_number: number
      home_score: number | null
      away_score: number | null
      winner_team_id: string | null
      mode: { name: string } | null
      map: { name: string; image_url: string | null } | null
    }[]).map((x) => ({
      id: x.id,
      number: x.map_number,
      mode: x.mode?.name ?? 'Mode',
      map: x.map?.name ?? 'Map',
      mapImageUrl: x.map?.image_url ?? null,
      homeScore: x.home_score,
      awayScore: x.away_score,
      winnerTeamId: x.winner_team_id,
      players: (lines ?? [])
        .filter((s) => s.map_number === x.map_number)
        .map((s) => ({
          key: s.player_key,
          userId: (s.user_id as string | null) ?? null,
          teamId: s.team_id,
          name: s.player_name,
          kills: s.kills,
          deaths: s.deaths,
        }))
        .sort((a, b) => b.kills / Math.max(b.deaths, 1) - a.kills / Math.max(a.deaths, 1) || b.kills - a.kills),
    }))

    // Screenshots: RLS only returns submissions to the two teams and staff; show via signed URLs.
    const paths = (subs ?? []).flatMap((s) => s.screenshot_paths.map((p) => ({ path: p, teamId: s.team_id })))
    if (paths.length) {
      const { data: signed } = await supabase.storage.from('screenshots').createSignedUrls(paths.map((p) => p.path), 3600)
      screenshots.value = paths
        .map((p, i) => ({ ...p, url: signed?.[i]?.signedUrl ?? '' }))
        .filter((p) => p.url)
    } else {
      screenshots.value = []
    }
    const ciIds = [...new Set((ci ?? []).flatMap((c) => c.player_ids))]
    const { data: ciPeople } = ciIds.length
      ? await supabase.from('profiles').select('id, discord_username, activision_id').in('id', ciIds)
      : { data: [] as { id: string; discord_username: string | null; activision_id: string | null }[] }
    const ciName = (id: string) => {
      const p = (ciPeople ?? []).find((x) => x.id === id)
      return playerName({ discordUsername: p?.discord_username, activisionId: p?.activision_id })
    }
    checkins.value = (ci ?? []).map((c) => ({ teamId: c.team_id, at: c.checked_in_at, players: c.player_ids.length, names: c.player_ids.map(ciName), source: c.source }))
    dispute.value = d?.[0] ? { status: d[0].status ?? 'open', reason: d[0].reason ?? '', resolution: d[0].resolution } : null
    loading.value = false
  }

  const filter = computed(() => toValue(id))
  useRealtime('match', [{ table: 'matches' }, { table: 'match_maps' }], () => void load())
  watch([filter, () => auth.isSignedIn], load, { immediate: true })
  return { match, maps, screenshots, checkins, dispute, loading, reload: load }
}

// ---- My next match (phone tab bar) ------------------------------------------------
/**
 * The id of the signed-in player's next unsettled match this season (any stage), or null. Feeds the
 * raised "My match" button in the phone tab bar; live-updated.
 */
export function useMyNextMatch() {
  const auth = useAuthStore()
  const matchId = ref<string | null>(null)
  const loading = ref(true)

  async function load() {
    const teamId = auth.team?.id
    if (!teamId) {
      matchId.value = null
      loading.value = false
      return
    }
    const { data } = await supabase
      .from('matches')
      .select('id')
      .or(`home_team_id.eq.${teamId},away_team_id.eq.${teamId}`)
      .not('status', 'in', '(confirmed,forfeit,cancelled)')
      .order('scheduled_at')
      .limit(1)
      .maybeSingle()
    matchId.value = data?.id ?? null
    loading.value = false
  }

  useRealtime('my-next-match', [{ table: 'matches' }], load, 1000)
  watch(
    () => auth.team?.id ?? null,
    () => {
      loading.value = true
      void load()
    },
    { immediate: true },
  )
  return { matchId, loading }
}
