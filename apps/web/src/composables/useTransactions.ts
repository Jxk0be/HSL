import { ref, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { supabase } from '@/lib/supabase'
import { toTransaction, type Transaction } from '@/lib/transactions'

const PAGE = 100

/** The public transactions feed (newest first), for one season or all, optionally one team; "Load more" pages back. */
export function useTransactions(seasonId: MaybeRefOrGetter<string | null | undefined>, teamId?: MaybeRefOrGetter<string | null | undefined>, pageSize = PAGE) {
  const rows = ref<Transaction[]>([])
  const loading = ref(true)
  const loadingMore = ref(false)
  const failed = ref(false)
  const hasMore = ref(false)
  let generation = 0

  async function fetchPage(before: number | null) {
    const { data, error } = await supabase.rpc('team_transactions_feed', {
      p_season_id: toValue(seasonId) ?? undefined,
      p_team_id: (teamId ? toValue(teamId) : null) ?? undefined,
      p_limit: pageSize,
      p_before: before ?? undefined,
    })
    if (error) throw error
    return (data ?? []).map(toTransaction)
  }

  async function load() {
    const gen = ++generation
    loading.value = true
    try {
      const page = await fetchPage(null)
      if (gen !== generation) return
      rows.value = page
      hasMore.value = page.length === pageSize
      failed.value = false
    } catch {
      if (gen !== generation) return
      rows.value = []
      hasMore.value = false
      failed.value = true
    }
    loading.value = false
  }

  async function loadMore() {
    const last = rows.value[rows.value.length - 1]
    if (!last || loadingMore.value) return
    const gen = generation
    loadingMore.value = true
    try {
      const page = await fetchPage(last.id)
      if (gen === generation) {
        rows.value = [...rows.value, ...page]
        hasMore.value = page.length === pageSize
      }
    } catch {
      if (gen === generation) failed.value = true
    }
    loadingMore.value = false
  }

  watch(() => [toValue(seasonId), teamId ? toValue(teamId) : null], () => void load(), { immediate: true })
  return { rows, loading, loadingMore, failed, hasMore, loadMore, reload: load }
}
