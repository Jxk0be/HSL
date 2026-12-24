import { ref, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'

export interface TeamPayment {
  paidAt: string
  /** Who paid and how. Private to Staff; null for Staff on the team. */
  note: string | null
  markedBy: string | null
}

/**
 * My Team: when Staff marked the viewer's team as paid (null = not yet). Pass a team only for its captain,
 * co-captain or manager; the database refuses everyone else. `known` = the answer is in.
 */
export function useMyTeamPayment(teamId: MaybeRefOrGetter<string | null | undefined>) {
  const paidAt = ref<string | null>(null)
  const known = ref(false)
  const loading = ref(true)

  async function load() {
    const id = toValue(teamId)
    known.value = false
    paidAt.value = null
    if (!id) {
      loading.value = false
      return
    }
    loading.value = true
    const { data, error } = await supabase.rpc('my_team_payment', { p_team_id: id })
    if (toValue(teamId) !== id) return
    known.value = !error
    paidAt.value = data ?? null
    loading.value = false
  }
  watch(() => toValue(teamId), load, { immediate: true })

  return { paidAt, known, loading }
}

/** Control center → Season → Team approvals: which teams have paid their entry fee (no entry = not paid). */
export function useTeamPayments(seasonId: MaybeRefOrGetter<string>) {
  const payments = ref(new Map<string, TeamPayment>())
  const loading = ref(true)
  const failed = ref(false)
  const busy = ref(false)

  async function load() {
    loading.value = true
    const { data, error } = await supabase.rpc('admin_team_payments', { p_season_id: toValue(seasonId) })
    failed.value = Boolean(error)
    if (!error) payments.value = new Map((data ?? []).map((p) => [p.team_id, { paidAt: p.paid_at, note: p.note, markedBy: p.marked_by }]))
    loading.value = false
  }
  watch(() => toValue(seasonId), load, { immediate: true })

  /** Marks a team paid (dated now), changes the comment of a paid one, or takes the mark back. */
  async function setPaid(teamId: string, paid: boolean, note: string): Promise<{ ok: true } | { ok: false; message: string }> {
    busy.value = true
    const { error } = await supabase.rpc('admin_set_team_paid', { p_team_id: teamId, p_paid: paid, p_note: note.trim() || undefined })
    if (!error) await load()
    busy.value = false
    return error ? { ok: false, message: dbErrorMessage(error) } : { ok: true }
  }

  return { payments, loading, failed, busy, reload: load, setPaid }
}
