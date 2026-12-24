import { ref, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'

export interface TeamPayment {
  paidAt: string
  /** Who paid and how. Private to Staff; null for Staff on the team. */
  note: string | null
  markedBy: string | null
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
