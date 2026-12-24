import { computed, ref, toValue, watch, type MaybeRefOrGetter, type Ref } from 'vue'
import { useIntervalFn, watchDebounced } from '@vueuse/core'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'
import { phaseOf, type TournamentPage, type TournamentSummary } from '@/lib/tournaments'
import { useAuthStore } from '@/stores/auth'
import type { Database, Json } from '@/types/database'
import { useRealtime } from './useRealtime'

export type Result = { ok: true; id?: string } | { ok: false; message: string }
type DbError = Parameters<typeof dbErrorMessage>[0]
export type InviteOption = Database['public']['Functions']['tournament_invite_options']['Returns'][number]

/** What the Control center form sends (admin_tournament_save). */
export interface TournamentDraft {
  name: string
  description: string
  starts_at: string
  registration_closes_at: string
  max_teams: number
  team_size: number
  max_subs: number
  min_rank: string
  max_rank: string
  modes: string[]
  semifinal_modes: string[]
  final_modes: string[]
  entry_fee: string
  prize_pool: string
}

/** Every tournament (Staff also get drafts), live. */
export function useTournamentList() {
  const auth = useAuthStore()
  const list = ref<TournamentSummary[]>([])
  const loading = ref(true)
  const failed = ref(false)
  async function load() {
    const { data, error } = await supabase.rpc('tournaments_list')
    failed.value = Boolean(error)
    if (!error) list.value = (data ?? []) as unknown as TournamentSummary[]
    loading.value = false
  }
  watch(() => auth.user?.id, () => void load(), { immediate: true })
  useRealtime('tournaments', [{ table: 'tournament_activity' }], () => void load())
  return { list, loading, failed, reload: load }
}

/** One tournament, live: teams, bracket, what the viewer can do, and the actions. Every action returns a message on failure. */
export function useTournament(tournamentId: MaybeRefOrGetter<string>) {
  const auth = useAuthStore()
  const page = ref<TournamentPage | null>(null)
  const loading = ref(true)
  const failed = ref(false)
  const busy = ref(false)
  let run = 0

  async function load() {
    const mine = ++run
    const { data, error } = await supabase.rpc('tournament_page', { p_tournament: toValue(tournamentId) })
    if (mine !== run) return
    // A failed refresh keeps what's on screen.
    failed.value = Boolean(error) && !page.value
    if (!error) page.value = data as unknown as TournamentPage | null
    loading.value = false
  }
  watch(
    [() => toValue(tournamentId), () => auth.user?.id],
    () => {
      page.value = null
      loading.value = true
      void load()
    },
    { immediate: true },
  )
  useRealtime('tournament', [{ table: 'tournament_activity', filter: `tournament_id=eq.${toValue(tournamentId)}` }], () => void load())

  async function act(call: PromiseLike<{ error: DbError | null; data?: unknown }>): Promise<Result> {
    busy.value = true
    const { error } = await call
    await load()
    busy.value = false
    return error ? { ok: false, message: dbErrorMessage(error) } : { ok: true }
  }

  // Registration closes by itself while the page is open.
  const now = ref(Date.now())
  useIntervalFn(() => (now.value = Date.now()), 15_000)
  const phase = computed(() => (page.value ? phaseOf(page.value.tournament, now.value) : null))
  const started = computed(() => Boolean(page.value && new Date(page.value.tournament.starts_at).getTime() <= now.value))
  const entryById = computed(() => new Map((page.value?.entries ?? []).map((e) => [e.id, e])))

  return {
    page,
    loading,
    failed,
    busy,
    phase,
    started,
    entryById,
    reload: load,
    register: (name: string, tag: string) => act(supabase.rpc('tournament_register', { p_tournament: toValue(tournamentId), p_name: name, p_tag: tag })),
    registerLeagueTeam: (team: string) => act(supabase.rpc('tournament_register', { p_tournament: toValue(tournamentId), p_league_team: team })),
    invite: (entry: string, user: string) => act(supabase.rpc('tournament_invite', { p_entry: entry, p_user: user })),
    answer: (entry: string, accept: boolean) => act(supabase.rpc('tournament_answer', { p_entry: entry, p_accept: accept })),
    removePlayer: (entry: string, user: string) => act(supabase.rpc('tournament_remove_player', { p_entry: entry, p_user: user })),
    withdraw: (entry: string) => act(supabase.rpc('tournament_withdraw', { p_entry: entry })),
    report: (match: string, home: number, away: number) => act(supabase.rpc('tournament_report', { p_match: match, p_home: home, p_away: away })),
    // Staff
    open: () => act(supabase.rpc('admin_tournament_open', { p_tournament: toValue(tournamentId) })),
    cancel: (reason?: string) => act(supabase.rpc('admin_tournament_cancel', { p_tournament: toValue(tournamentId), p_reason: reason })),
    removeEntry: (entry: string, reason: string) => act(supabase.rpc('admin_tournament_remove_entry', { p_entry: entry, p_reason: reason })),
    build: (seeds: string[]) => act(supabase.rpc('admin_tournament_build', { p_tournament: toValue(tournamentId), p_seeds: seeds })),
    /** A score, a forfeit, or neither to clear the result. */
    setResult: (match: string, result: { score?: [number, number]; forfeit?: string }, reason: string) =>
      act(supabase.rpc('admin_tournament_result', { p_match: match, p_home: result.score?.[0], p_away: result.score?.[1], p_forfeit: result.forfeit, p_reason: reason })),
  }
}

/** The active modes in series order (Hardpoint, Search & Destroy, Hijack: the best-of-5 order), or null when they can't be read. */
export async function loadModeRotation(): Promise<string[] | null> {
  const { data } = await supabase.from('game_modes').select('name, series_slot').eq('active', true).order('sort_order').order('name')
  if (!data?.length) return null
  const order = [1, 3, 2]
  const place = (slot: number | null) => (slot && order.includes(slot) ? order.indexOf(slot) : order.length)
  return [...data].sort((a, b) => place(a.series_slot) - place(b.series_slot)).map((m) => m.name)
}

/** Create a tournament, or change one. Returns its id. */
export async function saveTournament(id: string | null, draft: TournamentDraft): Promise<Result> {
  const { data, error } = await supabase.rpc('admin_tournament_save', { p_tournament: id ?? undefined, p_data: draft as unknown as Json })
  return error ? { ok: false, message: dbErrorMessage(error) } : { ok: true, id: data }
}

/** Players the captain can still invite, as they type. */
export function useTournamentInviteSearch(entryId: MaybeRefOrGetter<string>, query: Ref<string>) {
  const results = ref<InviteOption[]>([])
  const loading = ref(false)
  async function search(raw: string) {
    if (raw.trim().length < 2) {
      results.value = []
      loading.value = false
      return
    }
    const { data } = await supabase.rpc('tournament_invite_options', { p_entry: toValue(entryId), p_search: raw.trim() })
    if (raw !== query.value) return
    results.value = data ?? []
    loading.value = false
  }
  watch(query, (q) => (loading.value = q.trim().length >= 2))
  watchDebounced(query, search, { debounce: 250 })
  return { results, loading }
}
