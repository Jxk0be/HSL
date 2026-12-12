import { ref, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'
import { playerName } from '@/lib/players'
import type { Result } from '@/composables/useAdmin'

/** A player from the old site's import, or added by name on a stat sheet (Control center → Imported players). */
export interface ImportedPlayer {
  id: string
  name: string
  activisionId: string | null
  /** Last 4 digits of their Discord id, when the export had one. */
  discordHint: string | null
  team: { id: string; name: string; tag: string; status: string; hasCaptain: boolean } | null
  role: 'starter' | 'sub' | null
  isCaptain: boolean
  userId: string | null
  userName: string | null
  claimedAt: string | null
  note: string | null
  maps: number
  kills: number
  deaths: number
  recused: boolean
  /** Typed in by name on a stat sheet, not from the old site. */
  addedByName: boolean
  /** Tag of the last team they have stats for. */
  playedTag: string | null
}

/** An imported team still without a captain, with the players who have signed in so far. */
export interface CaptainlessTeam {
  id: string
  name: string
  tag: string
  members: { userId: string; name: string }[]
}

export interface AccountOption {
  id: string
  name: string
  activisionId: string | null
  teamTag: string | null
}

async function rpc<T>(p: PromiseLike<{ data: unknown; error: { code?: string; message: string } | null }>): Promise<Result<T>> {
  const { data, error } = await p
  return error ? { ok: false, message: dbErrorMessage(error) } : { ok: true, value: data as T }
}

export function useImportedPlayers() {
  const players = ref<ImportedPlayer[]>([])
  const captainless = ref<CaptainlessTeam[]>([])
  const loading = ref(true)
  const error = ref<string | null>(null)

  async function load() {
    const [list, teams] = await Promise.all([
      supabase.rpc('admin_imported_players'),
      supabase
        .from('teams')
        .select('id, name, tag, members:team_members(user_id, left_at, is_emergency, profile:profiles(activision_id, discord_username))')
        .is('captain_id', null)
        .not('imported_at', 'is', null)
        .eq('status', 'approved')
        .order('name'),
    ])
    if (list.error || teams.error) {
      error.value = dbErrorMessage((list.error ?? teams.error)!)
      loading.value = false
      return
    }
    error.value = null
    players.value = (list.data ?? []).map((r) => ({
      id: r.id,
      name: r.name,
      activisionId: r.activision_id,
      discordHint: r.discord_hint,
      team: r.team_id
        ? { id: r.team_id, name: r.team_name ?? '', tag: r.team_tag ?? '', status: r.team_status ?? '', hasCaptain: Boolean(r.team_has_captain) }
        : null,
      role: r.role === 'starter' || r.role === 'sub' ? r.role : null,
      isCaptain: r.is_captain,
      userId: r.user_id,
      userName: r.user_name,
      claimedAt: r.claimed_at,
      note: r.note,
      maps: r.maps,
      kills: r.kills,
      deaths: r.deaths,
      recused: r.recused,
      addedByName: r.source === 'sheet',
      playedTag: r.played_tag,
    }))
    captainless.value = (teams.data ?? []).map((t) => ({
      id: t.id,
      name: t.name,
      tag: t.tag,
      members: t.members
        .filter((m) => !m.left_at && !m.is_emergency)
        .map((m) => ({
          userId: m.user_id,
          name: playerName({ discordUsername: m.profile?.discord_username ?? null, activisionId: m.profile?.activision_id ?? null }),
        })),
    }))
    loading.value = false
  }

  async function after<T>(r: Result<T>): Promise<Result<T>> {
    if (r.ok) await load()
    return r
  }

  const link = async (importedId: string, userId: string) =>
    after(await rpc<string>(supabase.rpc('admin_link_imported_player', { p_imported_id: importedId, p_user_id: userId })))
  const merge = async (keepId: string, dropId: string) =>
    after(await rpc<void>(supabase.rpc('admin_merge_imported_players', { p_keep: keepId, p_drop: dropId })))
  const setCaptain = async (teamId: string, userId: string) =>
    after(await rpc<void>(supabase.rpc('admin_set_team_captain', { p_team_id: teamId, p_user_id: userId })))

  void load()
  return { players, captainless, loading, error, reload: load, link, merge, setCaptain }
}

/** Accounts to link an imported player to: search by Discord name or Activision ID. */
export async function searchAccounts(q: string): Promise<AccountOption[]> {
  const term = q.trim().replace(/[%_,()\\]/g, '')
  if (term.length < 2) return []
  const { data } = await supabase
    .from('profiles')
    .select('id, discord_username, activision_id, members:team_members(left_at, is_emergency, team:teams(tag))')
    .or(`discord_username.ilike.%${term}%,activision_id.ilike.%${term}%`)
    .order('discord_username')
    .limit(20)
  return (data ?? []).map((p) => ({
    id: p.id,
    name: playerName({ discordUsername: p.discord_username, activisionId: p.activision_id }),
    activisionId: p.activision_id,
    teamTag: p.members.find((m) => !m.left_at && !m.is_emergency)?.team?.tag ?? null,
  }))
}

/** Public: a team's imported players who haven't signed in yet. */
export function useTeamImportedPlayers(teamId: MaybeRefOrGetter<string | null | undefined>) {
  const players = ref<{ id: string; name: string; role: string; isCaptain: boolean }[]>([])
  const loading = ref(true)
  async function load() {
    const id = toValue(teamId)
    if (!id) {
      players.value = []
      loading.value = false
      return
    }
    loading.value = true
    const { data } = await supabase.rpc('team_imported_players', { p_team_id: id })
    players.value = (data ?? []).map((p) => ({ id: p.id, name: p.name, role: p.role, isCaptain: p.is_captain }))
    loading.value = false
  }
  watch(() => toValue(teamId), load, { immediate: true })
  return { players, loading, reload: load }
}
