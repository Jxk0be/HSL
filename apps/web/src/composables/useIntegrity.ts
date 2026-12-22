import { ref } from 'vue'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'

/**
 * Control center → Player Integrity (Integrity Director + Admins). One call, integrity_queue(),
 * returns the running season, open flags with contact details, active restrictions and recent
 * reviews (gated on is_integrity() in Postgres); integrity_rank_changes() returns rank drops and big
 * jumps players made on their profile. Actions: integrity_mark_valid, integrity_restrict,
 * admin_lift_integrity_restriction (Admins), integrity_check_now, integrity_rank_ok, integrity_rank_revert.
 */
export interface IntegrityPlayer {
  user_id: string
  discord_username: string | null
  discord_id: string | null
  avatar_url: string | null
  activision_id: string | null
  platform: string | null
  cod_rank: string | null
  twitch_handle: string | null
  youtube_handle: string | null
  x_handle: string | null
  tiktok_handle: string | null
  in_discord: boolean | null
  team: { id: string; name: string; tag: string; logo_url: string | null; division: string | null; captain: boolean; co_captain: boolean } | null
  recused: boolean
}

export interface IntegrityFlag {
  id: string
  season_id: string
  direction: 'high' | 'low'
  flagged_at: string
  maps: number
  kills: number
  deaths: number
  map_wins: number
  kd_pct: number
  win_pct_pct: number
  score: number
  pool_size: number
  division: string | null
  flag_team: { id: string; name: string; tag: string } | null
  /** Live numbers now (null once they're off the roster or the season is over). */
  now: { maps: number; kills: number; deaths: number; map_wins: number; score: number } | null
  player: IntegrityPlayer
}

export interface IntegrityRestriction {
  id: string
  season_id: string
  season: string | null
  review_id: string | null
  reason: string
  created_at: string
  created_by: string | null
  team: { id: string; name: string; tag: string } | null
  divisions: { id: string; name: string; tier: number }[]
  player: IntegrityPlayer
}

export interface IntegrityRecent {
  id: string
  direction: 'high' | 'low'
  status: 'valid' | 'restricted'
  reviewed_at: string | null
  reviewed_by: string | null
  review_note: string | null
  score: number
  lifted_at: string | null
  lift_note: string | null
  placed_division: string | null
  player: { user_id: string; discord_username: string | null; activision_id: string | null; avatar_url: string | null }
}

/** One reviewed flag, any season (integrity_history). */
export interface IntegrityHistoryEntry {
  id: string
  season: string
  direction: 'high' | 'low'
  status: 'valid' | 'restricted'
  flagged_at: string
  maps: number
  kills: number
  deaths: number
  map_wins: number
  score: number
  division: string | null
  team: { id: string; name: string; tag: string } | null
  reviewed_at: string | null
  reviewed_by: string | null
  review_note: string | null
  lifted_at: string | null
  lifted_by: string | null
  lift_note: string | null
  placed_division: string | null
  player: { user_id: string; discord_username: string | null; activision_id: string | null; avatar_url: string | null }
}

/** A rank drop or big jump a player made on their profile (integrity_rank_changes). */
export interface RankChange {
  id: string
  direction: 'drop' | 'jump'
  steps: number
  from_rank: string
  to_rank: string
  changed_at: string
  status: 'open' | 'ok' | 'reverted'
  reviewed_at: string | null
  reviewed_by: string | null
  review_note: string | null
  team_then: { id: string; name: string; tag: string } | null
  /** Their other flagged rank changes, any status. */
  other_changes: number
  player: IntegrityPlayer
}

export type CheckedRankChange = RankChange & { status: 'ok' | 'reverted' }

export interface IntegrityQueue {
  season: { id: string; name: string; status: string; divisions: number } | null
  min_maps: number
  open: IntegrityFlag[]
  restricted: IntegrityRestriction[]
  recent: IntegrityRecent[]
}

type Result = { ok: true } | { ok: false; message: string }

export function useIntegrity() {
  const queue = ref<IntegrityQueue | null>(null)
  const history = ref<IntegrityHistoryEntry[]>([])
  const rankChanges = ref<{ open: RankChange[]; reviewed: CheckedRankChange[] }>({ open: [], reviewed: [] })
  const loading = ref(true)
  const error = ref<string | null>(null)
  const busy = ref(false)

  async function load() {
    const [q, h, r] = await Promise.all([supabase.rpc('integrity_queue'), supabase.rpc('integrity_history'), supabase.rpc('integrity_rank_changes')])
    const e = q.error ?? h.error ?? r.error
    error.value = e ? dbErrorMessage(e) : null
    // jsonb from integrity_queue() / integrity_history(); shapes are fixed in the migrations
    // (player_integrity, integrity_history).
    queue.value = q.error ? null : (q.data as unknown as IntegrityQueue)
    history.value = h.error ? [] : ((h.data ?? []) as unknown as IntegrityHistoryEntry[])
    // jsonb from integrity_rank_changes() (migration rank_change_reviews).
    rankChanges.value = r.error || !r.data ? { open: [], reviewed: [] } : (r.data as unknown as { open: RankChange[]; reviewed: CheckedRankChange[] })
    loading.value = false
  }

  async function run(call: PromiseLike<{ error: { message: string; code?: string } | null }>): Promise<Result> {
    busy.value = true
    const { error: e } = await call
    busy.value = false
    if (e) return { ok: false, message: dbErrorMessage(e) }
    await load()
    return { ok: true }
  }

  const markValid = (reviewId: string, note: string) => run(supabase.rpc('integrity_mark_valid', { p_review_id: reviewId, p_note: note.trim() || undefined }))
  const restrict = (reviewId: string, reason: string) => run(supabase.rpc('integrity_restrict', { p_review_id: reviewId, p_reason: reason.trim() }))
  const lift = (restrictionId: string, divisionId: string | null, note: string) =>
    run(
      supabase.rpc('admin_lift_integrity_restriction', {
        p_restriction_id: restrictionId,
        p_division_id: divisionId ?? undefined,
        p_note: note.trim() || undefined,
      }),
    )

  const rankOk = (id: string, note: string) => run(supabase.rpc('integrity_rank_ok', { p_id: id, p_note: note.trim() || undefined }))
  const rankRevert = (id: string, reason: string) => run(supabase.rpc('integrity_rank_revert', { p_id: id, p_reason: reason.trim() }))

  async function checkNow(): Promise<{ ok: true; added: number } | { ok: false; message: string }> {
    busy.value = true
    const { data, error: e } = await supabase.rpc('integrity_check_now')
    busy.value = false
    if (e) return { ok: false, message: dbErrorMessage(e) }
    await load()
    return { ok: true, added: data ?? 0 }
  }

  void load()
  return { queue, history, rankChanges, loading, error, busy, reload: load, markValid, restrict, lift, rankOk, rankRevert, checkNow }
}

/**
 * Whether Player Integrity is on for the running season (seasons.integrity_enabled; off for
 * Season 1). When it's off the tab is grayed out as "Coming soon". Only loads for `allowed`
 * callers (Integrity Director or Admin); everyone else gets enabled = true and no request.
 */
export function useIntegrityStatus(allowed: () => boolean) {
  const enabled = ref(true)
  const season = ref<string | null>(null)
  const loading = ref(true)
  async function load() {
    if (!allowed()) {
      loading.value = false
      return
    }
    const { data, error } = await supabase.rpc('integrity_status')
    const v = (error ? null : data) as { enabled?: boolean; season?: string | null } | null
    enabled.value = v?.enabled ?? true
    season.value = v?.season ?? null
    loading.value = false
  }
  void load()
  return { enabled, season, loading, reload: load }
}
