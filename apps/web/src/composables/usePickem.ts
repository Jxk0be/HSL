import { computed, ref, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { useIntervalFn } from '@vueuse/core'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'
import { isMatchOpen, type Picks } from '@/lib/pickem'
import { useAuthStore } from '@/stores/auth'
import type { Database } from '@/types/database'
import type { MatchCardData } from './useMatches'
import { useRealtime } from './useRealtime'

export type PickemRow = Database['public']['Functions']['pickem_leaderboard']['Returns'][number]
export type PickemCrowd = Database['public']['Functions']['pickem_crowd']['Returns'][number]
type Result = { ok: true } | { ok: false; message: string }

export interface MyBracket {
  picks: Picks
  finalMaps: number
  savedAt: string
}

/** The optional last argument of the bracket functions: none in a season without divisions. */
const inDivision = (d: string | null) => (d ? { p_division_id: d } : {})

/**
 * A season's pick'em: my own picks, both leaderboards and, once picks close, how everyone picked.
 * Playoff brackets are per division (null = a season without them).
 */
export function usePickem(seasonId: MaybeRefOrGetter<string | null | undefined>, week: MaybeRefOrGetter<number | null>, divisionId: MaybeRefOrGetter<string | null> = null) {
  const auth = useAuthStore()
  const bracketOpen = ref(false)
  const myBracket = ref<MyBracket | null>(null)
  /** Match id → team id. */
  const myPicks = ref<Picks>({})
  const playoffBoard = ref<PickemRow[]>([])
  const seasonBoard = ref<PickemRow[]>([])
  const weekBoard = ref<PickemRow[]>([])
  const crowd = ref<PickemCrowd[]>([])
  const loading = ref(true)
  const failed = ref(false)
  const saving = ref(false)

  async function loadWeek() {
    const s = toValue(seasonId)
    const w = toValue(week)
    if (!s || w === null) return
    const { data } = await supabase.rpc('pickem_leaderboard', { p_season_id: s, p_stage: 'regular', p_week: w })
    if (data && w === toValue(week)) weekBoard.value = data
  }

  async function load() {
    const s = toValue(seasonId)
    const d = toValue(divisionId)
    const me = auth.user?.id
    if (!s) return
    const [open, playoff, season, shares, bracket, picks] = await Promise.all([
      supabase.rpc('pickem_bracket_open', { p_season_id: s, ...inDivision(d) }),
      supabase.rpc('pickem_leaderboard', { p_season_id: s, p_stage: 'playoff', ...inDivision(d) }),
      supabase.rpc('pickem_leaderboard', { p_season_id: s, p_stage: 'regular' }),
      supabase.rpc('pickem_crowd', { p_season_id: s, ...inDivision(d) }),
      me ? supabase.from('pickem_brackets').select('picks, final_maps, saved_at, bracket:playoff_brackets!inner(division_id)').eq('season_id', s).eq('user_id', me) : null,
      me ? supabase.from('pickem_picks').select('match_id, team_id, match:matches!inner(season_id)').eq('user_id', me).eq('match.season_id', s) : null,
      loadWeek(),
    ])
    if (s !== toValue(seasonId) || d !== toValue(divisionId) || me !== auth.user?.id) return
    failed.value = Boolean(open.error || playoff.error || season.error || shares.error || bracket?.error || picks?.error)
    if (!failed.value) {
      bracketOpen.value = open.data ?? false
      playoffBoard.value = playoff.data ?? []
      seasonBoard.value = season.data ?? []
      crowd.value = shares.data ?? []
      const b = bracket?.data?.find((x) => !d || x.bracket.division_id === d)
      myBracket.value = b ? { picks: b.picks as Picks, finalMaps: b.final_maps, savedAt: b.saved_at } : null
      myPicks.value = Object.fromEntries((picks?.data ?? []).map((p) => [p.match_id, p.team_id]))
    }
    loading.value = false
  }

  useRealtime('pickem', [{ table: 'matches' }], () => void load(), 1500)
  watch(
    [() => toValue(seasonId), () => auth.user?.id, () => toValue(divisionId)],
    () => {
      loading.value = true
      void load()
    },
    { immediate: true },
  )
  watch(() => toValue(week), () => void loadWeek())

  async function saveBracket(picks: Picks, finalMaps: number): Promise<Result> {
    const s = toValue(seasonId)
    if (!s) return { ok: false, message: 'No season is running.' }
    saving.value = true
    const { error } = await supabase.rpc('pickem_save_bracket', { p_season_id: s, p_picks: picks, p_final_maps: finalMaps, ...inDivision(toValue(divisionId)) })
    await load()
    saving.value = false
    return error ? { ok: false, message: dbErrorMessage(error) } : { ok: true }
  }

  /** Saved right away; shown at once and put back if it's refused. */
  async function pickMatch(matchId: string, teamId: string): Promise<Result> {
    const before = myPicks.value[matchId]
    myPicks.value = { ...myPicks.value, [matchId]: teamId }
    const { error } = await supabase.rpc('pickem_pick', { p_match_id: matchId, p_team_id: teamId })
    if (!error) return { ok: true }
    const back = { ...myPicks.value }
    if (before) back[matchId] = before
    else delete back[matchId]
    myPicks.value = back
    return { ok: false, message: dbErrorMessage(error) }
  }

  return { bracketOpen, myBracket, myPicks, playoffBoard, seasonBoard, weekBoard, crowd, loading, failed, saving, saveBracket, pickMatch, reload: load }
}

export interface PlayerBracket extends MyBracket {
  userId: string
}

/** Every bracket of the season (and division), oldest first. RLS returns only your own unless you're an Admin. Null when it failed. */
export async function loadAllBrackets(seasonId: string, divisionId: string | null): Promise<PlayerBracket[] | null> {
  const { data } = await supabase
    .from('pickem_brackets')
    .select('user_id, picks, final_maps, saved_at, bracket:playoff_brackets!inner(division_id)')
    .eq('season_id', seasonId)
    .order('saved_at')
  return data?.filter((b) => !divisionId || b.bracket.division_id === divisionId).map((b) => ({ userId: b.user_id, picks: b.picks as Picks, finalMaps: b.final_maps, savedAt: b.saved_at })) ?? null
}

/** What the signed-in player can still pick, for the dashboard: an unmade playoff bracket, or matches this week. */
export function usePickemTodo(seasonId: MaybeRefOrGetter<string | null | undefined>, matches: MaybeRefOrGetter<MatchCardData[]>) {
  const auth = useAuthStore()
  const needsBracket = ref(false)
  const picked = ref(new Set<string>())
  const loaded = ref(false)
  const now = ref(Date.now())
  useIntervalFn(() => (now.value = Date.now()), 60_000)
  watch(
    [() => toValue(seasonId), () => auth.user?.id],
    async ([s, me]) => {
      loaded.value = false
      if (!s || !me) return
      // The playoffs have one bracket per division: any of them still open without mine counts.
      const [brackets, mine, picks] = await Promise.all([
        supabase.from('playoff_brackets').select('id, division_id').eq('season_id', s),
        supabase.from('pickem_brackets').select('bracket_id').eq('season_id', s).eq('user_id', me),
        supabase.from('pickem_picks').select('match_id').eq('user_id', me),
      ])
      if (brackets.error || mine.error || picks.error) return
      const missing = brackets.data.filter((b) => !mine.data.some((m) => m.bracket_id === b.id))
      const open = await Promise.all(missing.map((b) => supabase.rpc('pickem_bracket_open', { p_season_id: s, ...inDivision(b.division_id) })))
      if (open.some((o) => o.error)) return
      needsBracket.value = open.some((o) => o.data)
      picked.value = new Set(picks.data.map((p) => p.match_id))
      loaded.value = true
    },
    { immediate: true },
  )
  const WEEK_MS = 7 * 86_400_000
  const matchesLeft = computed(() =>
    loaded.value
      ? toValue(matches).filter((m) => isMatchOpen(m, now.value) && Date.parse(m.scheduledAt) - now.value < WEEK_MS && !picked.value.has(m.id)).length
      : 0,
  )
  return { needsBracket: computed(() => loaded.value && needsBracket.value), matchesLeft }
}
