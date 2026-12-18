import { computed, effectScope, ref } from 'vue'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'
import { banLine, buildBanLookup, toTeamBan, type BannedTeamRow, type TeamBan } from '@/lib/teamBans'
import { useRealtime } from './useRealtime'

// One shared list for the whole app (it's tiny), refreshed when a team row changes.
const bans = ref<TeamBan[]>([])
const loaded = ref(false)
let started = false

async function loadBans() {
  const { data } = await supabase.rpc('banned_teams')
  bans.value = ((data ?? []) as BannedTeamRow[]).map(toTeamBan)
  loaded.value = true
}

/** Teams banned from the league and their players, for the "Banned" marks on every page. */
export function useTeamBans() {
  if (!started) {
    started = true
    effectScope(true).run(() => useRealtime('team-bans', [{ table: 'matches' }], () => void loadBans(), 1500))
    void loadBans()
  }
  const lookup = computed(() => buildBanLookup(bans.value))
  const teamBan = (teamId: string | null | undefined) => (teamId ? (lookup.value.byTeam.get(teamId) ?? null) : null)
  const playerBan = (userId: string | null | undefined) => (userId ? (lookup.value.byUser.get(userId) ?? null) : null)
  return {
    bans,
    loaded,
    reload: loadBans,
    teamBan,
    playerBan,
    isTeamBanned: (teamId: string | null | undefined) => teamBan(teamId) !== null,
    isPlayerBanned: (userId: string | null | undefined) => playerBan(userId) !== null,
    banLine,
  }
}

export interface TeamBanPreview {
  team: { id: string; name: string; tag: string; status: string; season_status: string; banned_at: string | null }
  players: { id: string; name: string; role: string; in_discord: boolean; staff_role: string | null; is_me: boolean }[]
  forfeits: { id: string; label: string; stage: string; bracket_slot: string | null; status: string }[]
  disputed: number
  channels: number
}

/** Control center → Teams → Ban team (Admins only). */
export function useTeamBanAdmin() {
  const busy = ref(false)

  async function preview(teamId: string): Promise<{ ok: true; value: TeamBanPreview } | { ok: false; message: string }> {
    const { data, error } = await supabase.rpc('admin_team_ban_preview', { p_team_id: teamId })
    if (error) return { ok: false, message: dbErrorMessage(error) }
    return { ok: true, value: data as unknown as TeamBanPreview }
  }

  async function ban(
    teamId: string,
    reason: string,
    confirm: string,
  ): Promise<{ ok: true; value: { players: number; forfeits: number } } | { ok: false; message: string }> {
    busy.value = true
    const { data, error } = await supabase.rpc('admin_ban_team', { p_team_id: teamId, p_reason: reason, p_confirm: confirm })
    busy.value = false
    if (error) return { ok: false, message: dbErrorMessage(error) }
    await loadBans()
    const r = (data ?? {}) as { players?: number; forfeits?: number }
    return { ok: true, value: { players: r.players ?? 0, forfeits: r.forfeits ?? 0 } }
  }

  return { busy, preview, ban }
}
