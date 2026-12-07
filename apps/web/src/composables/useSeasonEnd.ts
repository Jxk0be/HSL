import { ref } from 'vue'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'
import { parseCleanup, parsePreview, type CleanupStatus, type EndSeasonPreview } from '@/lib/endSeason'

type Result = { ok: true } | { ok: false; message: string }

/** Control center → Season: preview and end the season (Admins), and follow the Discord cleanup. */
export function useSeasonEnd() {
  const preview = ref<EndSeasonPreview | null>(null)
  const cleanup = ref<CleanupStatus | null>(null)
  const loading = ref(false)

  async function loadPreview(seasonId: string): Promise<Result> {
    loading.value = true
    const { data, error } = await supabase.rpc('season_end_preview', { p_season_id: seasonId })
    loading.value = false
    if (error) return { ok: false, message: dbErrorMessage(error) }
    preview.value = parsePreview(data)
    return { ok: true }
  }

  async function endSeason(seasonId: string, confirm: string): Promise<Result> {
    const { error } = await supabase.rpc('admin_end_season', { p_season_id: seasonId, p_confirm: confirm })
    if (error) return { ok: false, message: dbErrorMessage(error) }
    return { ok: true }
  }

  async function loadCleanup(seasonId: string): Promise<void> {
    const { data, error } = await supabase.rpc('season_cleanup_status', { p_season_id: seasonId })
    if (!error) cleanup.value = parseCleanup(data)
  }

  /** Admins: run the Discord cleanup again (starts over; everything already removed is skipped). */
  async function rerunCleanup(seasonId: string): Promise<Result> {
    const { data, error } = await supabase.functions.invoke<{ ok: boolean; error?: string }>('discord-sync', {
      body: { action: 'season_cleanup', season_id: seasonId },
    })
    if (error || !data?.ok) return { ok: false, message: data?.error ?? 'Could not start the Discord cleanup.' }
    await loadCleanup(seasonId)
    return { ok: true }
  }

  return { preview, cleanup, loading, loadPreview, endSeason, loadCleanup, rerunCleanup }
}
