import { computed, onScopeDispose, ref, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { useRealtime } from '@/composables/useRealtime'
import { toPoll, withAnswer, type Poll, type PollRow } from '@/lib/availability'
import { dbErrorMessage } from '@/lib/errors'
import { supabase } from '@/lib/supabase'

/**
 * A match's availability poll, for its two teams and staff. Picks show at once and are saved a moment
 * later in one go; `onError` gets a message when a save fails.
 */
export function useAvailability(
  matchId: MaybeRefOrGetter<string>,
  me: MaybeRefOrGetter<{ id: string; side: 'home' | 'away' } | null>,
  onError: (message: string) => void,
) {
  const saved = ref<Poll | null>(null)
  const loading = ref(true)
  const saving = ref(false)
  /** Picks not confirmed by the server yet. */
  const draft = ref<string[] | null>(null)
  let timer: ReturnType<typeof setTimeout> | undefined

  async function load() {
    const id = toValue(matchId)
    const { data, error } = await supabase.rpc('match_availability_poll', { p_match_id: id })
    if (id !== toValue(matchId)) return
    // Nothing waits on the poll: if it can't be read, it just isn't shown.
    if (!error) saved.value = data ? toPoll(data as unknown as PollRow) : null
    loading.value = false
  }

  const poll = computed(() => {
    const who = toValue(me)
    return saved.value && who && draft.value ? withAnswer(saved.value, who.id, who.side, draft.value) : saved.value
  })
  const mine = computed(() => poll.value?.people.find((p) => p.id === toValue(me)?.id) ?? null)

  async function save() {
    clearTimeout(timer)
    timer = undefined
    const sent = draft.value
    if (!sent) return
    saving.value = true
    const { error } = await supabase.rpc('save_availability', { p_match_id: toValue(matchId), p_slots: sent })
    if (error) onError(dbErrorMessage(error))
    await load()
    // Keep picks made while this was saving: their own save is on its way.
    if (draft.value === sent || error) draft.value = null
    saving.value = false
  }
  function pick(slots: string[]) {
    draft.value = slots
    clearTimeout(timer)
    timer = setTimeout(() => void save(), 600)
  }

  watch(() => toValue(matchId), () => {
    loading.value = true
    saved.value = null
    draft.value = null
    void load()
  }, { immediate: true })
  useRealtime('availability', [{ table: 'match_availability', filter: `match_id=eq.${toValue(matchId)}` }], () => void load())
  onScopeDispose(() => {
    if (timer) void save()
  })
  return { poll, mine, loading, saving, pick, reload: load }
}
