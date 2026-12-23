import { computed, effectScope, onScopeDispose, ref, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'
import { toLineup, toSteps, toVeto, turnTeamId, type LineupMap, type OrderStep, type Veto, type VetoTemplate } from '@/lib/veto'
import { useAuthStore } from '@/stores/auth'
import type { Json } from '@/types/database'
import type { MatchCardData } from './useMatches'
import { useRealtime } from './useRealtime'

type Result = { ok: true } | { ok: false; message: string }
const STEP_COLUMNS = 'position, team_id, action, mode_id, map_number, map_id, value, auto, by_staff'

/** A match's veto, or null (none, or it can't be read: the page then works as it does without one). */
export async function loadVeto(matchId: string): Promise<Veto | null> {
  const [{ data: row }, { data: steps }] = await Promise.all([
    supabase.from('map_vetoes').select('*').eq('match_id', matchId).maybeSingle(),
    supabase.from('map_veto_steps').select(STEP_COLUMNS).eq('match_id', matchId),
  ])
  return row ? toVeto(row, steps ?? []) : null
}

/** The map veto of one match, live, with the captains' and staff's actions. */
export function useMatchVeto(matchId: MaybeRefOrGetter<string | null | undefined>, seasonId: MaybeRefOrGetter<string | null | undefined>) {
  const auth = useAuthStore()
  const veto = ref<Veto | null>(null)
  /** Whether this match's season has the map veto on. */
  const enabled = ref(false)
  /** Uploaded map art by map id (the rest use the bundled art). */
  const art = ref(new Map<string, string>())
  const loading = ref(true)
  const busy = ref(false)
  /** Server clock minus this device's: a 60-second countdown can't trust the viewer's clock. */
  const skew = ref(0)
  let latest = 0

  async function load() {
    const id = toValue(matchId)
    if (!id) return
    const run = ++latest
    const v = await loadVeto(id)
    if (run !== latest) return
    veto.value = v
    loading.value = false
  }

  /** Reads the server's clock; when a turn has run out, this also plays it. */
  async function touch() {
    const id = toValue(matchId)
    if (!id || !auth.isSignedIn) return
    const sent = Date.now()
    const { data } = await supabase.rpc('veto_touch', { p_match_id: id })
    if (data) skew.value = new Date(data).getTime() - (sent + Date.now()) / 2
  }

  async function call(fn: () => PromiseLike<{ error: { code?: string; message: string } | null }>): Promise<Result> {
    busy.value = true
    const { error } = await fn()
    await load()
    busy.value = false
    return error ? { ok: false, message: dbErrorMessage(error) } : { ok: true }
  }

  watch(
    () => toValue(matchId),
    () => {
      veto.value = null
      loading.value = true
      void load()
    },
    { immediate: true },
  )
  watch(
    () => toValue(seasonId),
    async (id) => {
      if (!id) return
      const { data } = await supabase.from('seasons').select('map_veto_enabled').eq('id', id).maybeSingle()
      enabled.value = data?.map_veto_enabled === true
    },
    { immediate: true },
  )

  watch(
    () => veto.value !== null,
    async (has) => {
      if (!has || art.value.size) return
      const { data } = await supabase.from('maps').select('id, image_url').not('image_url', 'is', null)
      art.value = new Map((data ?? []).map((m) => [m.id, m.image_url!]))
    },
  )

  const running = computed(() => veto.value?.status === 'running')
  watch(running, (on) => on && void touch(), { immediate: true })
  // A missed live update must not leave a captain looking at an old turn.
  // Early vetoes run for days, so those are checked less often.
  let ticks = 0
  const poll = setInterval(() => {
    if (running.value && document.visibilityState === 'visible' && (!veto.value?.early || ++ticks % 6 === 0)) void load()
  }, 5000)
  onScopeDispose(() => clearInterval(poll))
  useRealtime('veto', [{ table: 'map_vetoes' }], () => void load(), 100)

  return {
    veto,
    enabled,
    loading,
    busy,
    skew,
    art,
    touch,
    reload: load,
    act: (position: number, choice: string) =>
      call(() => supabase.rpc('veto_act', { p_match_id: toValue(matchId)!, p_position: position, p_choice: choice })),
    staff: (action: string, reason: string, payload: Json = {}) =>
      call(() => supabase.rpc('admin_veto', { p_match_id: toValue(matchId)!, p_action: action, p_reason: reason, p_payload: payload })),
    /** Staff: why a veto can't start, or null. */
    problem: async (): Promise<string | null> => {
      const { data } = await supabase.rpc('veto_problem', { p_match_id: toValue(matchId)! })
      return data || null
    },
  }
}

// ---- Lineups on match cards: one small shared list, read only once a card could need it ----------
const lineups = ref(new Map<string, LineupMap[]>())
let started = false
async function loadLineups() {
  const { data } = await supabase
    .from('map_vetoes')
    .select('match_id, lineup')
    .eq('status', 'done')
    .gte('completed_at', new Date(Date.now() - 14 * 24 * 3600_000).toISOString())
  lineups.value = new Map((data ?? []).map((r) => [r.match_id, toLineup(r.lineup)]))
}
/** The vetoed maps of a match still to be played: from the end of an early veto on, else from 15 minutes before. */
export function useVetoLineup(match: () => MatchCardData) {
  const soon = computed(() => {
    const m = match()
    return !m.timeTbd && !['confirmed', 'forfeit', 'cancelled'].includes(m.status) && (m.scheduleBy !== null || new Date(m.scheduledAt).getTime() <= Date.now() + 15 * 60_000)
  })
  watch(
    soon,
    (on) => {
      if (!on || started) return
      started = true
      effectScope(true).run(() => useRealtime('veto-lineups', [{ table: 'map_vetoes' }], () => void loadLineups(), 1000))
      void loadLineups()
    },
    { immediate: true },
  )
  return computed(() => (soon.value ? (lineups.value.get(match().id) ?? null) : null))
}

/** Matches whose map veto waits for the viewer's team. Captain, co-captain and manager only. */
export function useVetoTurns() {
  const auth = useAuthStore()
  const mine = ref(new Set<string>())
  const teamId = computed(() => (auth.team && (auth.team.isCaptain || auth.team.isCoCaptain || auth.team.role === 'manager') ? auth.team.id : null))
  async function load() {
    const id = teamId.value
    const { data } = id
      ? await supabase.from('map_vetoes').select('*').eq('status', 'running').is('paused_at', null).or(`home_team_id.eq.${id},away_team_id.eq.${id}`)
      : { data: [] }
    if (data && id === teamId.value) mine.value = new Set(data.filter((r) => turnTeamId(toVeto(r, [])) === id).map((r) => r.match_id))
  }
  watch(teamId, load, { immediate: true })
  useRealtime('my-vetoes', [{ table: 'map_vetoes' }], () => void load())
  return mine
}

// ---- Orders and pool (Control center, Map pool page) ---------------------------------------------
export function useVetoTemplates() {
  const templates = ref<VetoTemplate[]>([])
  /** "mapId:modeId" pairs left out of vetoes. */
  const outOfPool = ref(new Set<string>())
  /** The running season plays with the veto. */
  const inUse = ref(false)
  const loading = ref(true)
  const busy = ref(false)

  async function load() {
    const [t, mm, s] = await Promise.all([
      supabase.from('veto_templates').select('key, seconds, steps'),
      supabase.from('map_modes').select('map_id, mode_id').eq('in_veto_pool', false),
      supabase.from('seasons').select('map_veto_enabled').in('status', ['signups', 'regular', 'playoffs']).maybeSingle(),
    ])
    templates.value = (t.data ?? []).map((x) => ({ key: x.key, seconds: x.seconds, steps: toSteps(x.steps) }))
    outOfPool.value = new Set((mm.data ?? []).map((x) => `${x.map_id}:${x.mode_id}`))
    inUse.value = s.data?.map_veto_enabled === true
    loading.value = false
  }
  async function run(fn: () => PromiseLike<{ error: { code?: string; message: string } | null }>): Promise<Result> {
    busy.value = true
    const { error } = await fn()
    await load()
    busy.value = false
    return error ? { ok: false, message: dbErrorMessage(error) } : { ok: true }
  }
  void load()
  return {
    templates,
    outOfPool,
    inUse,
    loading,
    busy,
    save: (key: string, seconds: number, steps: OrderStep[]) =>
      run(() => supabase.rpc('admin_save_veto_template', { p_key: key, p_seconds: seconds, p_steps: steps as unknown as Json })),
    setInPool: (mapId: string, modeId: string, on: boolean) =>
      run(() => supabase.from('map_modes').update({ in_veto_pool: on }).eq('map_id', mapId).eq('mode_id', modeId)),
  }
}
