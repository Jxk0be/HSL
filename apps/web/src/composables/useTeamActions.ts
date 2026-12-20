import { ref } from 'vue'
import { supabase } from '@/lib/supabase'
import { compressImage } from '@/lib/image'
import { useAuthStore } from '@/stores/auth'
import { dbErrorMessage } from '@/lib/errors'
import { removePublicFiles, storagePath } from '@/lib/publicFiles'
import type { BringBackResult, ReturningTeam } from '@/lib/returningTeam'
import type { MemberRole } from '@/lib/teams'

const TAKEN = 'That team name or tag is already taken this season.'

type Result = { ok: true } | { ok: false; message: string }

/**
 * Captain and player roster actions. Every rule (roster size, role caps, one team per season,
 * roster lock, change limits) is enforced in Postgres; these just call it and translate errors.
 */
export function useTeamActions() {
  const auth = useAuthStore()
  const busy = ref(false)

  async function run(fn: () => PromiseLike<{ error: { code?: string; message: string } | null }>, unique?: string): Promise<Result> {
    busy.value = true
    const { error } = await fn()
    busy.value = false
    if (error) return { ok: false, message: dbErrorMessage(error, undefined, unique) }
    return { ok: true }
  }

  async function createTeam(input: { seasonId: string; name: string; tag: string; description?: string | null; divisionId?: string | null }) {
    const uid = auth.user?.id
    if (!uid) return { ok: false, message: 'Log in first.' } as const
    busy.value = true
    const { data, error } = await supabase
      .from('teams')
      .insert({
        season_id: input.seasonId,
        name: input.name.trim(),
        tag: input.tag.trim(),
        description: input.description ?? null,
        captain_id: uid,
        requested_division_id: input.divisionId ?? null,
      })
      .select('id')
      .single()
    busy.value = false
    if (error) return { ok: false, message: dbErrorMessage(error, 'Could not create the team.', TAKEN) } as const
    await auth.refresh()
    return { ok: true, id: data.id } as const
  }

  /**
   * Bring last season's team back (bring_back_team()), then copy its logo and banner into the new team's own
   * folder: each season keeps its own files, since replacing an image deletes the old one.
   */
  async function bringBackTeam(
    old: ReturningTeam,
    input: { name: string; tag: string; divisionId: string | null; asManager: boolean; invites: string[] },
  ) {
    busy.value = true
    const { data, error } = await supabase.rpc('bring_back_team', {
      p_team_id: old.id,
      p_name: input.name,
      p_tag: input.tag,
      p_division_id: input.divisionId ?? undefined,
      p_as_manager: input.asManager,
      p_invites: input.invites,
    })
    if (error) {
      busy.value = false
      return { ok: false, message: dbErrorMessage(error, 'Could not bring the team back.') } as const
    }
    const result = data as unknown as BringBackResult
    const copied = await Promise.all([
      copyImage(result.team_id, 'logo_url', old.logo_url),
      copyImage(result.team_id, 'banner_url', old.banner_url),
    ])
    await auth.refresh()
    busy.value = false
    return { ok: true, result, imagesCopied: copied.every(Boolean) } as const
  }

  /** False when there was an image and it couldn't be copied. */
  async function copyImage(teamId: string, column: 'logo_url' | 'banner_url', url: string | null): Promise<boolean> {
    if (!url) return true
    const from = storagePath('team-logos', url)
    // Not one of our files: nothing to copy, the link works for both seasons.
    if (!from) return (await setImage(teamId, column, url)).ok
    const to = `${teamId}/${column === 'logo_url' ? 'logo' : 'banner'}-${Date.now()}.${from.split('.').pop()}`
    const { error } = await supabase.storage.from('team-logos').copy(from, to)
    if (error) return false
    const { data } = supabase.storage.from('team-logos').getPublicUrl(to)
    return (await setImage(teamId, column, data.publicUrl)).ok
  }

  const updateTeam = (
    teamId: string,
    patch: { name?: string; tag?: string; description?: string | null },
  ) =>
    run(() => supabase.from('teams').update(patch).eq('id', teamId), TAKEN)

  /** Points the team at a new logo or banner (null = none), then removes whichever file ends up unused. */
  async function setImage(teamId: string, column: 'logo_url' | 'banner_url', url: string | null): Promise<Result> {
    busy.value = true
    const { data: before } = await supabase.from('teams').select('logo_url, banner_url').eq('id', teamId).maybeSingle()
    const { data, error } = await supabase
      .from('teams')
      .update(column === 'logo_url' ? { logo_url: url } : { banner_url: url })
      .eq('id', teamId)
      .select('id')
    const saved = !error && data.length > 0
    await removePublicFiles('team-logos', [saved ? before?.[column] : url])
    busy.value = false
    if (error) return { ok: false, message: dbErrorMessage(error) }
    return saved ? { ok: true } : { ok: false, message: "You can't change this team's images." }
  }

  async function uploadLogo(teamId: string, file: File): Promise<Result> {
    busy.value = true
    const ext = file.type === 'image/png' ? 'png' : file.type === 'image/webp' ? 'webp' : 'jpg'
    const path = `${teamId}/logo-${Date.now()}.${ext}`
    const { error } = await supabase.storage.from('team-logos').upload(path, file, {
      contentType: file.type,
      cacheControl: '31536000',
    })
    busy.value = false
    if (error) return { ok: false, message: 'Could not upload the logo. Use a PNG, JPG or WebP under 1 MB.' }
    const { data } = supabase.storage.from('team-logos').getPublicUrl(path)
    return setImage(teamId, 'logo_url', data.publicUrl)
  }

  /** Compress to WebP (1600px wide max) and upload next to the logo, then save the URL. */
  async function uploadBanner(teamId: string, file: File): Promise<Result> {
    busy.value = true
    let blob: Blob
    let ext: string
    try {
      ;({ blob, ext } = await compressImage(file, 1600))
    } catch {
      busy.value = false
      return { ok: false, message: 'Could not read that image. Use a PNG, JPG or WebP.' }
    }
    const path = `${teamId}/banner-${Date.now()}.${ext}`
    const { error } = await supabase.storage.from('team-logos').upload(path, blob, {
      contentType: blob.type || `image/${ext}`,
      cacheControl: '31536000',
    })
    busy.value = false
    if (error) return { ok: false, message: 'Could not upload the banner. Try a smaller image.' }
    const { data } = supabase.storage.from('team-logos').getPublicUrl(path)
    return setImage(teamId, 'banner_url', data.publicUrl)
  }

  const removeBanner = (teamId: string) => setImage(teamId, 'banner_url', null)

  const setRole = (memberId: string, role: MemberRole) =>
    run(() => supabase.from('team_members').update({ role }).eq('id', memberId))

  /** The captain takes the team's manager spot instead of a player spot (right after creating it). */
  async function becomeManager(teamId: string) {
    const uid = auth.user?.id
    if (!uid) return { ok: false, message: 'Log in first.' } as const
    return run(() =>
      supabase
        .from('team_members')
        .update({ role: 'manager' as MemberRole })
        .eq('team_id', teamId)
        .eq('user_id', uid)
        .eq('is_emergency', false)
        .is('left_at', null),
    )
  }

  const setCoCaptain = (teamId: string, userId: string | null) =>
    run(() => supabase.from('teams').update({ co_captain_id: userId }).eq('id', teamId))

  const transferCaptaincy = (teamId: string, userId: string) =>
    run(() => supabase.rpc('transfer_captaincy', { p_team_id: teamId, p_new_captain: userId }))

  const removePlayer = (teamId: string, userId: string) =>
    run(() => supabase.rpc('remove_player', { p_team_id: teamId, p_user_id: userId }))

  async function leaveTeam(teamId: string) {
    const result = await run(() => supabase.rpc('leave_team', { p_team_id: teamId }))
    if (result.ok) await auth.refresh()
    return result
  }

  /** Captain only: every player (captain included) becomes a free agent; see disband_team(). */
  async function disbandTeam(teamId: string) {
    const result = await run(() => supabase.rpc('disband_team', { p_team_id: teamId }))
    if (result.ok) await auth.refresh()
    return result
  }

  const invite = (teamId: string, userId: string, role?: MemberRole) =>
    run(() => supabase.rpc('invite_player', { p_team_id: teamId, p_user_id: userId, p_role: role }))

  const cancelInvite = (inviteId: string) => run(() => supabase.rpc('cancel_invite', { p_invite_id: inviteId }))

  return {
    busy,
    createTeam,
    bringBackTeam,
    updateTeam,
    uploadLogo,
    uploadBanner,
    removeBanner,
    setRole,
    becomeManager,
    setCoCaptain,
    transferCaptaincy,
    removePlayer,
    leaveTeam,
    disbandTeam,
    invite,
    cancelInvite,
  }
}
