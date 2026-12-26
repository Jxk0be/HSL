import { ref, watch } from 'vue'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'
import { ACCEPTED_IMAGE_TYPES, compressToFit } from '@/lib/image'
import { playerName } from '@/lib/players'
import type { LookingFor, OpenSpots } from '@/lib/recruiting'

/**
 * Team recruiting posts. Writes go through recruit_save / recruit_remove / recruit_interest (the
 * database checks captaincy, open spots and eligibility, and queues the #teams-recruiting card and
 * the team-channel ping).
 */
type Result = { ok: true } | { ok: false; message: string }

const BUCKET = 'team-logos'
const FLYER_MAX_BYTES = 1024 * 1024
const flyerUrl = (path: string | null) => (path ? supabase.storage.from(BUCKET).getPublicUrl(path).data.publicUrl : null)

export interface RecruitCard {
  postId: string
  teamId: string
  teamName: string
  teamTag: string
  logoUrl: string | null
  /** The post's own image. */
  flyerUrl: string | null
  /** The team's banner, shown when there's no flyer. */
  bannerUrl: string | null
  pending: boolean
  lookingFor: LookingFor
  /** Empty = any role. */
  roles: string[]
  availability: string | null
  note: string | null
  updatedAt: string
  spots: OpenSpots
  /** Only with 2+ divisions. */
  division: string | null
  /** Your rank is above the team's division, so you can't join it. */
  aboveDivision: boolean
}

/** Teams recruiting page: every active post with the team's open spots. */
export function useRecruitBoard() {
  const posts = ref<RecruitCard[]>([])
  const loading = ref(true)
  const error = ref<string | null>(null)

  async function load() {
    const { data, error: err } = await supabase.rpc('recruit_board')
    loading.value = false
    if (err) {
      error.value = dbErrorMessage(err, 'Could not load the recruiting posts.')
      return
    }
    error.value = null
    posts.value = (data ?? []).map((r) => ({
      postId: r.post_id,
      teamId: r.team_id,
      teamName: r.team_name,
      teamTag: r.team_tag,
      logoUrl: r.logo_url,
      flyerUrl: flyerUrl(r.flyer_path),
      bannerUrl: r.banner_url,
      pending: r.team_status === 'pending',
      lookingFor: r.looking_for as LookingFor,
      roles: r.roles ?? [],
      availability: r.availability,
      note: r.note,
      updatedAt: r.updated_at,
      spots: { open: r.open, startersOpen: r.starters_open, subsOpen: r.subs_open },
      division: r.division_name,
      aboveDivision: r.above_division,
    }))
  }

  void load()
  return { posts, loading, error, reload: load }
}

/** Post IDs the signed-in player has already said they're interested in. */
export function useMyRecruitInterest(userId: () => string | null | undefined) {
  const postIds = ref(new Set<string>())
  const busy = ref<string | null>(null)
  const loading = ref(true)

  async function load() {
    const uid = userId()
    if (!uid) {
      postIds.value = new Set()
      loading.value = false
      return
    }
    const { data } = await supabase.from('team_recruit_interest').select('post_id').eq('user_id', uid)
    postIds.value = new Set((data ?? []).map((r) => r.post_id))
    loading.value = false
  }

  async function interested(postId: string): Promise<Result> {
    busy.value = postId
    const { error } = await supabase.rpc('recruit_interest', { p_post_id: postId })
    busy.value = null
    if (error) return { ok: false, message: dbErrorMessage(error, 'Could not send that.') }
    postIds.value = new Set([...postIds.value, postId])
    return { ok: true }
  }

  watch(userId, load, { immediate: true })
  return { postIds, busy, loading, interested }
}

export interface MyRecruitPost {
  id: string
  lookingFor: LookingFor
  roles: string[]
  availability: string | null
  note: string | null
  flyerUrl: string | null
  updatedAt: string
}

export interface InterestedPlayer {
  id: string
  name: string
  activisionId: string | null
  avatarUrl: string | null
  platform: string | null
  callingCard: string | null
  /** Ranks above the team's division, so an invite would be refused. */
  aboveDivision: boolean
  at: string
}

export interface RecruitInput {
  lookingFor: LookingFor
  roles: string[]
  availability: string | null
  note: string | null
}

/** My team → Looking for players: the team's active post, who's interested, and the open spots. */
export function useTeamRecruitPost(teamId: () => string | null | undefined) {
  const post = ref<MyRecruitPost | null>(null)
  const interested = ref<InterestedPlayer[]>([])
  const spots = ref<OpenSpots>({ open: 0, startersOpen: 0, subsOpen: 0 })
  const loading = ref(true)
  const saving = ref(false)

  async function load() {
    const id = teamId()
    if (!id) {
      post.value = null
      interested.value = []
      loading.value = false
      return
    }
    const [{ data: p }, { data: s }] = await Promise.all([
      supabase
        .from('team_recruit_posts')
        .select('id, looking_for, roles, availability, note, flyer_path, updated_at')
        .eq('team_id', id)
        .eq('active', true)
        .maybeSingle(),
      supabase.rpc('team_open_spots', { p_team_id: id }),
    ])
    const sp = Array.isArray(s) ? s[0] : s
    spots.value = { open: sp?.open ?? 0, startersOpen: sp?.starters_open ?? 0, subsOpen: sp?.subs_open ?? 0 }
    post.value = p
      ? { id: p.id, lookingFor: p.looking_for as LookingFor, roles: p.roles ?? [], availability: p.availability, note: p.note, flyerUrl: flyerUrl(p.flyer_path), updatedAt: p.updated_at }
      : null
    if (p) {
      const [{ data: rows }, { data: above }] = await Promise.all([
        supabase
          .from('team_recruit_interest')
          .select('created_at, player:profiles(id, discord_username, activision_id, avatar_url, platform, calling_card)')
          .eq('post_id', p.id)
          .order('created_at', { ascending: false }),
        supabase.rpc('recruit_above_division', { p_post_id: p.id }),
      ])
      const aboveIds = new Set(above ?? [])
      interested.value = (rows ?? []).flatMap((r) =>
        r.player
          ? [
              {
                id: r.player.id,
                name: playerName({ discordUsername: r.player.discord_username, activisionId: r.player.activision_id }),
                activisionId: r.player.activision_id,
                avatarUrl: r.player.avatar_url,
                platform: r.player.platform,
                callingCard: r.player.calling_card,
                aboveDivision: aboveIds.has(r.player.id),
                at: r.created_at,
              },
            ]
          : [],
      )
    } else {
      interested.value = []
    }
    loading.value = false
  }

  async function save(teamIdValue: string, v: RecruitInput): Promise<Result> {
    saving.value = true
    const { error } = await supabase.rpc('recruit_save', {
      p_team_id: teamIdValue,
      p_looking_for: v.lookingFor,
      p_roles: v.roles,
      p_availability: v.availability ?? '',
      p_note: v.note ?? '',
    })
    saving.value = false
    if (error) return { ok: false, message: dbErrorMessage(error, 'Could not save the post.') }
    await load()
    return { ok: true }
  }

  /** Puts an image on the active post, or takes it off (null). Call it after save(). */
  async function setFlyer(teamIdValue: string, file: File | null): Promise<Result> {
    const id = post.value?.id
    if (!id) return { ok: false, message: 'Post first, then add a flyer.' }
    saving.value = true
    const r = file ? await uploadFlyer(id, teamIdValue, file) : await removeFlyer(id)
    saving.value = false
    if (r.ok) await load()
    return r
  }

  async function remove(): Promise<Result> {
    if (!post.value) return { ok: true }
    saving.value = true
    const { error } = await supabase.rpc('recruit_remove', { p_post_id: post.value.id })
    saving.value = false
    if (error) return { ok: false, message: dbErrorMessage(error, 'Could not take the post down.') }
    await load()
    return { ok: true }
  }

  watch(teamId, load, { immediate: true })
  return { post, interested, spots, loading, saving, save, setFlyer, remove, reload: load }
}

async function uploadFlyer(postId: string, teamId: string, file: File): Promise<Result> {
  if (!ACCEPTED_IMAGE_TYPES.includes(file.type)) return { ok: false, message: 'Use a PNG, JPG or WebP image.' }
  let image: { blob: Blob; ext: string }
  try {
    image = await compressToFit(file, FLYER_MAX_BYTES)
  } catch {
    return { ok: false, message: 'Could not read that image. Try a smaller one.' }
  }
  const path = `${teamId}/flyer-${Date.now()}.${image.ext}`
  const { error: uploadError } = await supabase.storage.from(BUCKET).upload(path, image.blob, {
    contentType: image.blob.type || `image/${image.ext}`,
    cacheControl: '31536000',
  })
  if (uploadError) return { ok: false, message: 'Could not upload the flyer. Try again.' }
  const { data: old, error } = await supabase.rpc('recruit_set_flyer', { p_post_id: postId, p_path: path })
  // Whichever file ends up unused goes.
  const unused = error ? path : old
  if (unused) await supabase.storage.from(BUCKET).remove([unused])
  return error ? { ok: false, message: dbErrorMessage(error, 'Could not save the flyer.') } : { ok: true }
}

/** Takes the flyer off a post and leaves the post up: the team's captains, or Staff who aren't on the team. */
export async function removeFlyer(postId: string): Promise<Result> {
  const { data: old, error } = await supabase.rpc('recruit_set_flyer', { p_post_id: postId })
  if (error) return { ok: false, message: dbErrorMessage(error, 'Could not remove the flyer.') }
  if (old) await supabase.storage.from(BUCKET).remove([old])
  return { ok: true }
}

/** Admins take any post down from the Teams recruiting page. */
export async function removeRecruitPost(postId: string): Promise<Result> {
  const { error } = await supabase.rpc('recruit_remove', { p_post_id: postId })
  return error ? { ok: false, message: dbErrorMessage(error) } : { ok: true }
}
