import { ref } from 'vue'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'
import type { Result } from '@/composables/useAdmin'
import type { ClaimablePlayer, ClaimStatus, MyClaim, MyClaimState } from '@/lib/importedClaims'

async function rpc<T>(p: PromiseLike<{ data: unknown; error: { code?: string; message: string } | null }>): Promise<Result<T>> {
  const { data, error } = await p
  return error ? { ok: false, message: dbErrorMessage(error) } : { ok: true, value: data as T }
}

interface RawClaims {
  season_over?: boolean
  linked: { name: string; team_name: string | null; team_tag: string | null } | null
  claims: {
    id: string
    status: ClaimStatus
    note: string | null
    review_note: string | null
    reviewed_at: string | null
    created_at: string
    name: string
    activision_id: string | null
    team_name: string | null
    team_tag: string | null
  }[]
}

const team = (name: string | null, tag: string | null) => (name && tag ? { name, tag } : null)

/** The signed-in player's Season 1 claim: status, search, claim and cancel. */
export function useMyImportedClaims() {
  const state = ref<MyClaimState>({ linked: null, claims: [] })
  const loading = ref(true)
  const error = ref<string | null>(null)

  async function load() {
    const { data, error: err } = await supabase.rpc('my_imported_claims')
    if (err) {
      error.value = dbErrorMessage(err)
      loading.value = false
      return
    }
    const raw = data as unknown as RawClaims
    error.value = null
    state.value = {
      seasonOver: raw.season_over === true,
      linked: raw.linked ? { name: raw.linked.name, team: team(raw.linked.team_name, raw.linked.team_tag) } : null,
      claims: raw.claims.map(
        (c): MyClaim => ({
          id: c.id,
          status: c.status,
          note: c.note,
          reviewNote: c.review_note,
          reviewedAt: c.reviewed_at,
          createdAt: c.created_at,
          name: c.name,
          activisionId: c.activision_id,
          team: team(c.team_name, c.team_tag),
        }),
      ),
    }
    loading.value = false
  }

  async function after<T>(r: Result<T>): Promise<Result<T>> {
    if (r.ok) await load()
    return r
  }

  const claim = async (importedId: string, note: string) =>
    after(await rpc<string>(supabase.rpc('claim_imported_player', { p_imported_id: importedId, p_note: note.trim() || undefined })))
  const cancel = async (claimId: string) => after(await rpc<void>(supabase.rpc('cancel_imported_claim', { p_claim_id: claimId })))

  void load()
  return { state, loading, error, reload: load, claim, cancel }
}

/** Unclaimed imported players (no Discord ids), filtered by name, Activision ID or team. */
export async function searchClaimable(q: string): Promise<Result<ClaimablePlayer[]>> {
  const { data, error } = await supabase.rpc('claimable_imported_players', { p_search: q.trim() || undefined })
  if (error) return { ok: false, message: dbErrorMessage(error) }
  return {
    ok: true,
    value: (data ?? []).map((r) => ({
      id: r.id,
      name: r.name,
      activisionId: r.activision_id,
      team: r.team_id ? { id: r.team_id, name: r.team_name, tag: r.team_tag, logoUrl: r.team_logo_url } : null,
      role: r.role === 'starter' || r.role === 'sub' ? r.role : null,
      isCaptain: r.is_captain,
    })),
  }
}

/** Control center → Imported players → Claims. */
export interface StaffClaim {
  id: string
  status: ClaimStatus
  note: string | null
  createdAt: string
  reviewedAt: string | null
  reviewNote: string | null
  reviewer: string | null
  user: { id: string; discordName: string | null; avatarUrl: string | null; activisionId: string | null; teamTag: string | null }
  imported: {
    id: string
    name: string
    activisionId: string | null
    linked: boolean
    team: { id: string; name: string; tag: string } | null
    role: 'starter' | 'sub' | null
    isCaptain: boolean
    maps: number
    kills: number
    deaths: number
  }
  discordCheck: 'match' | 'mismatch' | 'none'
  otherPending: number
  recused: boolean
}

export function useStaffImportedClaims() {
  const claims = ref<StaffClaim[]>([])
  const loading = ref(true)
  const error = ref<string | null>(null)

  async function load() {
    const { data, error: err } = await supabase.rpc('admin_imported_claims')
    if (err) {
      error.value = dbErrorMessage(err)
      loading.value = false
      return
    }
    error.value = null
    claims.value = (data ?? []).map((r) => ({
      id: r.id,
      status: r.status as ClaimStatus,
      note: r.note,
      createdAt: r.created_at,
      reviewedAt: r.reviewed_at,
      reviewNote: r.review_note,
      reviewer: r.reviewer_name,
      user: {
        id: r.user_id,
        discordName: r.user_discord_name,
        avatarUrl: r.user_avatar_url,
        activisionId: r.user_activision_id,
        teamTag: r.user_team_tag,
      },
      imported: {
        id: r.imported_id,
        name: r.imported_name,
        activisionId: r.imported_activision_id,
        linked: r.imported_linked,
        team: r.team_id ? { id: r.team_id, name: r.team_name, tag: r.team_tag } : null,
        role: r.role === 'starter' || r.role === 'sub' ? r.role : null,
        isCaptain: r.is_captain,
        maps: r.maps,
        kills: r.kills,
        deaths: r.deaths,
      },
      discordCheck: r.discord_check === 'match' || r.discord_check === 'mismatch' ? r.discord_check : 'none',
      otherPending: r.other_pending,
      recused: r.recused,
    }))
    loading.value = false
  }

  const review = async (claimId: string, approve: boolean, note: string) => {
    const r = await rpc<{ status: string; result: string | null }>(
      supabase.rpc('admin_review_imported_claim', { p_claim_id: claimId, p_approve: approve, p_note: note.trim() || undefined }),
    )
    if (r.ok) await load()
    return r
  }

  void load()
  return { claims, loading, error, reload: load, review }
}
