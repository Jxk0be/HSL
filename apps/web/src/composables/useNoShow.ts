import { computed, onScopeDispose, ref, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { dbErrorMessage } from '@/lib/errors'
import { hasNoShows, nextNoShowChange, noShowPhase, toNoShow, type NoShowMatch, type NoShowRow, type NoShowState } from '@/lib/noShow'
import { supabase } from '@/lib/supabase'

type Result = { ok: true; bracketExists?: boolean } | { ok: false; message: string }

/**
 * A match's no-show report, and whether the viewer's team can send one. `version` = anything that can
 * change the answer (check-ins, the match status): the match itself already reloads in realtime.
 */
export function useNoShow(match: MaybeRefOrGetter<NoShowMatch | null>, version: MaybeRefOrGetter<unknown> = null) {
  const state = ref<NoShowState | null>(null)
  const loading = ref(true)
  const busy = ref(false)
  const now = ref(Date.now())
  const phase = computed(() => {
    const m = toValue(match)
    return m ? noShowPhase(m, now.value) : null
  })
  let run = 0
  let timer: ReturnType<typeof setTimeout> | undefined

  async function load() {
    const m = toValue(match)
    const mine = ++run
    clearTimeout(timer)
    now.value = Date.now()
    if (!m || !hasNoShows(m)) {
      state.value = null
      loading.value = false
      return
    }
    const next = nextNoShowChange(m, now.value)
    // A second late, so the server's clock is past it too.
    if (next && next - now.value < 24 * 3600_000) timer = setTimeout(() => void load(), next - now.value + 1000)
    // Nothing can be reported before the start.
    if (now.value < Date.parse(m.scheduledAt)) {
      state.value = null
      loading.value = false
      return
    }
    const { data, error } = await supabase.rpc('match_no_show', { p_match_id: m.id })
    if (mine !== run) return
    if (!error) state.value = data ? toNoShow(data as unknown as NoShowRow) : null
    loading.value = false
  }

  async function report(matchId: string): Promise<Result> {
    busy.value = true
    const { error } = await supabase.rpc('report_no_show', { p_match_id: matchId })
    await load()
    busy.value = false
    return error ? { ok: false, message: dbErrorMessage(error) } : { ok: true }
  }
  async function overturn(matchId: string, reason: string): Promise<Result> {
    busy.value = true
    const { data, error } = await supabase.rpc('admin_overturn_no_show', { p_match_id: matchId, p_reason: reason })
    await load()
    busy.value = false
    return error ? { ok: false, message: dbErrorMessage(error) } : { ok: true, bracketExists: (data as { bracket_exists?: boolean } | null)?.bracket_exists === true }
  }

  watch(
    () => {
      const m = toValue(match)
      return [m?.id, m?.scheduledAt, m?.status, m?.timeTbd, toValue(version)] as const
    },
    () => void load(),
    { immediate: true },
  )
  onScopeDispose(() => clearTimeout(timer))
  return { state, phase, loading, busy, report, overturn }
}
