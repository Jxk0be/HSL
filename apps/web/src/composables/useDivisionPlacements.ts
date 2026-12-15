import { ref } from 'vue'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'
import type { CodRank } from '@/lib/validation/profile'

/** A player Staff placed in a division by hand this season (Season 2 plan, default 4). */
export interface DivisionPlacement {
  userId: string
  name: string
  activisionId: string | null
  rank: CodRank | null
  divisionId: string
  divisionName: string
  reason: string
  placedBy: string | null
  placedAt: string
  teamTag: string | null
}

type Result = { ok: true } | { ok: false; message: string }

/**
 * Staff: who is placed in which division this season. A placement wins over the player's rank for their free agent
 * tag and lets them create, join or be invited to a team in that division. Every change is in the public audit log.
 */
export function useDivisionPlacements() {
  const placements = ref<DivisionPlacement[]>([])
  const loading = ref(true)
  const error = ref<string | null>(null)
  const busy = ref(false)

  async function load() {
    const { data, error: err } = await supabase.rpc('admin_division_placements')
    error.value = err ? "Couldn't load the placed players." : null
    placements.value = (data ?? []).map((p) => ({
      userId: p.user_id,
      name: p.name,
      activisionId: p.activision_id,
      rank: p.rank,
      divisionId: p.division_id,
      divisionName: p.division_name,
      reason: p.reason,
      placedBy: p.placed_by_name,
      placedAt: p.placed_at,
      teamTag: p.team_tag,
    }))
    loading.value = false
  }

  async function call(divisionId: string | null, userId: string, reason: string | null): Promise<Result> {
    busy.value = true
    const { error: err } = await supabase.rpc('admin_place_player', {
      p_user: userId,
      // Null takes the placement back; the generated types don't know the argument may be null.
      p_division: divisionId as string,
      p_reason: reason ?? undefined,
    })
    busy.value = false
    if (err) return { ok: false, message: dbErrorMessage(err, "Couldn't save the placement.") }
    await load()
    return { ok: true }
  }

  /** Places a player (or moves them to another division). The reason shows in the public audit log. */
  const place = (userId: string, divisionId: string, reason: string) => call(divisionId, userId, reason)
  /** Takes the placement back: their rank decides again. */
  const remove = (userId: string) => call(null, userId, null)

  void load()
  return { placements, loading, error, busy, reload: load, place, remove }
}
