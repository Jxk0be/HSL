import { onScopeDispose, ref, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { useRealtime } from '@/composables/useRealtime'
import { hasPlayerCheckin, toCheckinState, type CheckinMatch, type CheckinRow, type CheckinState } from '@/lib/checkin'
import { dbErrorMessage } from '@/lib/errors'
import { supabase } from '@/lib/supabase'
import { useAuthStore } from '@/stores/auth'

type Result = { ok: true } | { ok: false; message: string }

/**
 * Who is checked in for a match where every player checks in for themselves. `state` is null for other
 * matches and for viewers who can't see it (`canSee`: the two teams, casters and staff).
 */
export function useMatchCheckins(match: MaybeRefOrGetter<CheckinMatch | null>, canSee: MaybeRefOrGetter<boolean>) {
  const state = ref<CheckinState | null>(null)
  const loading = ref(true)
  const busy = ref(false)
  let run = 0

  async function load() {
    const m = toValue(match)
    const mine = ++run
    if (!m || !toValue(canSee) || !hasPlayerCheckin(m)) {
      state.value = null
      loading.value = false
      return
    }
    const { data, error } = await supabase.rpc('match_checkin_state', { p_match_id: m.id })
    if (mine !== run) return
    if (!error) state.value = data ? toCheckinState(data as unknown as CheckinRow) : null
    loading.value = false
  }

  async function write(p: PromiseLike<{ error: { code?: string; message: string } | null }>): Promise<Result> {
    busy.value = true
    const { error } = await p
    await load()
    busy.value = false
    return error ? { ok: false, message: dbErrorMessage(error) } : { ok: true }
  }
  const checkIn = (matchId: string, isIn: boolean) => write(supabase.rpc('player_check_in', { p_match_id: matchId, p_in: isIn }))
  const staffSet = (matchId: string, userId: string, isIn: boolean, reason: string) =>
    write(supabase.rpc('admin_set_checkin', { p_match_id: matchId, p_user_id: userId, p_in: isIn, p_reason: reason }))

  // Check-in closes when the match starts, with the page open.
  let closing: ReturnType<typeof setTimeout> | undefined
  watch(
    () => {
      const m = toValue(match)
      return [m?.id, m?.scheduledAt, m?.status, m?.timeTbd, toValue(canSee)] as const
    },
    ([, at]) => {
      clearTimeout(closing)
      const left = at ? Date.parse(at) - Date.now() : 0
      if (left > 0 && left < 24 * 3600_000) closing = setTimeout(() => void load(), left + 1000)
      void load()
    },
    { immediate: true },
  )
  useRealtime('player-checkins', [{ table: 'player_checkins' }], () => void load())
  onScopeDispose(() => clearTimeout(closing))
  return { state, loading, busy, checkIn, staffSet, reload: load }
}

/** Matches the viewer is checked in for or marked out of. Null until known, so nobody is asked twice. */
export function useMyCheckins() {
  const auth = useAuthStore()
  const done = ref<Set<string> | null>(null)
  async function load() {
    const me = auth.user?.id
    if (!me) {
      done.value = null
      return
    }
    const [mine, out] = await Promise.all([
      supabase.from('player_checkins').select('match_id').eq('user_id', me).is('withdrawn_at', null),
      supabase.from('match_absences').select('match_id').eq('user_id', me),
    ])
    if (me !== auth.user?.id || mine.error || out.error) return
    done.value = new Set([...mine.data, ...out.data].map((r) => r.match_id))
  }
  watch(() => auth.user?.id, load, { immediate: true })
  useRealtime('my-checkins', [{ table: 'player_checkins' }], () => void load())
  return { done }
}
