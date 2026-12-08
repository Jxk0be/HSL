import { computed, ref, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'
import { assessAll, type AnalysisRow, type Career, type PlayerKind } from '@/lib/analysis'

/**
 * Control center → Analysis (Admin + Staff). The table (admin_player_analysis, one row per player
 * key, all-time or one season) with each row's suggested tier, and one player's career
 * (admin_player_career). Both are gated on is_admin() in Postgres.
 */
export function usePlayerAnalysis(seasonId: MaybeRefOrGetter<string | null | undefined>) {
  const rows = ref<AnalysisRow[]>([])
  const loading = ref(true)
  const error = ref<string | null>(null)

  async function load() {
    const s = toValue(seasonId)
    const { data, error: e } = await supabase.rpc('admin_player_analysis', s ? { p_season_id: s } : {})
    error.value = e ? dbErrorMessage(e) : null
    // The generated types mark every column non-null; team, Activision ID etc. can be null.
    rows.value = (data ?? []).map((r) => ({
      ...r,
      kind: r.kind as PlayerKind,
      user_id: r.user_id ?? null,
      activision_id: r.activision_id ?? null,
      discord_username: r.discord_username ?? null,
      avatar_url: r.avatar_url ?? null,
      calling_card: r.calling_card ?? null,
      aliases: r.aliases ?? [],
      team_id: r.team_id ?? null,
      team_name: r.team_name ?? null,
      team_tag: r.team_tag ?? null,
      team_logo_url: r.team_logo_url ?? null,
      team_names: r.team_names ?? [],
      kd: Number(r.kd),
      win_pct: Number(r.win_pct),
      last_played: r.last_played ?? null,
      hidden_reason: r.hidden_reason ?? null,
    }))
    loading.value = false
  }
  watch(() => toValue(seasonId), () => {
    loading.value = true
    void load()
  }, { immediate: true })

  const assessments = computed(() => assessAll(rows.value))
  return { rows, assessments, loading, error, reload: load }
}

/** One player's career (null = no counted map under this key). */
export function usePlayerCareer(playerKey: MaybeRefOrGetter<string>) {
  const career = ref<Career | null>(null)
  const loading = ref(true)
  const error = ref<string | null>(null)

  async function load() {
    const { data, error: e } = await supabase.rpc('admin_player_career', { p_player_key: toValue(playerKey) })
    error.value = e ? dbErrorMessage(e) : null
    career.value = (data as unknown as Career | null) ?? null
    loading.value = false
  }
  watch(() => toValue(playerKey), () => {
    loading.value = true
    void load()
  }, { immediate: true })
  return { career, loading, error, reload: load }
}
