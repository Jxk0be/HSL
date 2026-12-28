import { ref, watch } from 'vue'
import { useIntervalFn } from '@vueuse/core'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'
import type { ScrimBoard } from '@/lib/scrims'
import { useAuthStore } from '@/stores/auth'
import { useRealtime } from './useRealtime'

type Result = { ok: true } | { ok: false; message: string }
const EMPTY: ScrimBoard = { team_id: null, can_manage: false, scrims: [] }

/** /scrims, live: open posts, set scrims, and the actions of people who set up their team's scrims (and Staff). */
export function useScrims() {
  const auth = useAuthStore()
  const board = ref<ScrimBoard>(EMPTY)
  const loading = ref(true)
  const error = ref<string | null>(null)
  const busy = ref(false)
  let run = 0

  async function load() {
    const mine = ++run
    const { data, error: e } = await supabase.rpc('scrim_board')
    if (mine !== run) return
    // A failed refresh keeps what's on screen.
    error.value = e && loading.value ? "The scrims didn't load. Check your connection and try again." : null
    if (!e) {
      board.value = data as unknown as ScrimBoard
      loading.value = false
    } else if (loading.value) loading.value = false
  }
  async function reload() {
    loading.value = true
    await load()
  }
  watch(() => [auth.user?.id, auth.team?.id], () => void load(), { immediate: true })
  useRealtime('scrims', [{ table: 'scrim_activity' }], () => void load())

  // Posts leave the list by themselves when they start.
  const now = ref(Date.now())
  useIntervalFn(() => (now.value = Date.now()), 15_000)

  async function act(call: PromiseLike<{ error: { code?: string; message: string } | null }>): Promise<Result> {
    busy.value = true
    const { error: e } = await call
    await load()
    busy.value = false
    return e ? { ok: false, message: dbErrorMessage(e) } : { ok: true }
  }

  return {
    board,
    loading,
    error,
    busy,
    now,
    reload,
    post: (startsAt: Date, bestOf: number, note: string) => act(supabase.rpc('scrim_post', { p_starts_at: startsAt.toISOString(), p_best_of: bestOf, p_note: note })),
    accept: (id: string) => act(supabase.rpc('scrim_accept', { p_scrim: id })),
    cancel: (id: string) => act(supabase.rpc('scrim_cancel', { p_scrim: id })),
    /** Staff, with a public reason. */
    remove: (id: string, reason: string) => act(supabase.rpc('admin_remove_scrim', { p_scrim: id, p_reason: reason })),
  }
}
