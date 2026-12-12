import { computed, ref } from 'vue'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'
import { renderAchievementArt } from '@/lib/image'
import { playerName } from '@/lib/players'
import type { Rarity } from '@/lib/achievements'
import type { XpRule } from '@/composables/useAchievements'

/**
 * Control center → Achievements. Admin and Staff (is_admin()) write achievements directly (RLS and
 * achievements_guard re-check everything, the audit trigger logs it); by-hand ones and XP values go
 * through their own functions.
 */
export interface AdminAchievement {
  id: string
  name: string
  description: string
  metric: string
  target: number
  modeId: string | null
  seasonId: string | null
  rarity: Rarity
  icon: string
  imageUrl: string | null
  active: boolean
  /** Players who have it. */
  holderIds: string[]
}

export interface AchievementGoal {
  metric: string
  target: number
  modeId: string | null
  seasonId: string | null
}
export interface AchievementInput {
  name: string
  description: string
  rarity: Rarity
  icon: string
  /** Left out when the goal is locked because players already have it. */
  goal?: AchievementGoal
  /** A new picture, 'remove' for the drawn medal, or undefined to leave it. */
  image?: File | 'remove'
}
export interface Holder {
  id: string
  name: string
}

type Result = { ok: true } | { ok: false; message: string }
const fail = (message: string): Result => ({ ok: false, message })

const BUCKET = 'achievements'
const TAKEN = 'There is already an achievement with that name.'
const GONE = 'That achievement is gone. Refresh the page.'

function storagePath(publicUrl: string | null): string | null {
  const i = publicUrl?.indexOf(`/${BUCKET}/`) ?? -1
  return !publicUrl || i < 0 ? null : decodeURIComponent(publicUrl.slice(i + BUCKET.length + 2).split('?')[0] ?? '')
}
async function removeFile(path: string | null) {
  if (path) await supabase.storage.from(BUCKET).remove([path])
}

async function uploadArt(achievementId: string, file: File): Promise<{ path: string; url: string } | { message: string }> {
  let art: { blob: Blob; ext: string }
  try {
    art = await renderAchievementArt(file)
  } catch {
    return { message: 'Could not read that image. Use a PNG, JPG or WebP.' }
  }
  const bucket = supabase.storage.from(BUCKET)
  const path = `${achievementId}/art-${Date.now()}.${art.ext}`
  const { error } = await bucket.upload(path, art.blob, { contentType: art.blob.type, upsert: false })
  if (error) return { message: 'Could not upload the image. Try a simpler or smaller one.' }
  return { path, url: bucket.getPublicUrl(path).data.publicUrl }
}

/** How many players meet a goal today, or null when the count failed. */
export async function previewGoal(goal: AchievementGoal): Promise<number | null> {
  const { data, error } = await supabase.rpc('admin_preview_achievement', {
    p_metric: goal.metric,
    p_target: goal.target,
    p_mode_id: goal.modeId ?? undefined,
    p_season_id: goal.seasonId ?? undefined,
  })
  return error ? null : data
}

export async function loadHolders(achievementId: string): Promise<Holder[] | null> {
  const { data, error } = await supabase
    .from('player_achievements')
    .select('user_id, profile:profiles!player_achievements_user_id_fkey(discord_username, activision_id)')
    .eq('achievement_id', achievementId)
    .not('unlocked_at', 'is', null)
  if (error) return null
  return data
    .map((r) => ({ id: r.user_id, name: playerName({ discordUsername: r.profile.discord_username, activisionId: r.profile.activision_id }) }))
    .sort((a, b) => a.name.localeCompare(b.name))
}

export function useAchievementAdmin() {
  const achievements = ref<AdminAchievement[]>([])
  const rules = ref<XpRule[]>([])
  const modes = ref<{ id: string; name: string; active: boolean }[]>([])
  const seasons = ref<{ id: string; name: string }[]>([])
  const loading = ref(true)
  const failed = ref(false)
  const busy = ref(false)

  async function load() {
    const [a, x, m, s] = await Promise.all([
      supabase
        .from('achievements')
        .select('id, name, description, metric, target, mode_id, season_id, rarity, icon, image_url, active, holders:player_achievements(user_id)')
        .not('holders.unlocked_at', 'is', null)
        .order('sort_order')
        .order('created_at'),
      supabase.from('xp_rules').select('key, label, points').order('sort_order'),
      supabase.from('game_modes').select('id, name, active').order('sort_order').order('name'),
      supabase.from('seasons').select('id, name').order('created_at', { ascending: false }),
    ])
    failed.value = !!(a.error || x.error || m.error || s.error)
    if (a.data) {
      achievements.value = a.data.map((r) => ({
        id: r.id,
        name: r.name,
        description: r.description,
        metric: r.metric,
        target: Number(r.target),
        modeId: r.mode_id,
        seasonId: r.season_id,
        rarity: r.rarity as Rarity,
        icon: r.icon,
        imageUrl: r.image_url,
        active: r.active,
        holderIds: r.holders.map((h) => h.user_id),
      }))
    }
    if (x.data) rules.value = x.data
    if (m.data) modes.value = m.data
    if (s.data) seasons.value = s.data
    loading.value = false
  }
  void load()

  const xpFor = computed(() => {
    const points = new Map(rules.value.map((r) => [r.key, r.points]))
    return (rarity: Rarity) => points.get(`achievement_${rarity}`) ?? 0
  })

  async function run(fn: () => Promise<Result>): Promise<Result> {
    busy.value = true
    try {
      const r = await fn()
      if (r.ok) await load()
      return r
    } finally {
      busy.value = false
    }
  }

  /** Creates (no `existing`) or edits. The picture goes up first, and whichever file ends up unused is removed. */
  const save = (input: AchievementInput, existing: AdminAchievement | null) =>
    run(async () => {
      const id = existing?.id ?? crypto.randomUUID()
      const up = input.image instanceof File ? await uploadArt(id, input.image) : null
      if (up && 'message' in up) return fail(up.message)
      const fields = {
        name: input.name.trim(),
        description: input.description.trim(),
        rarity: input.rarity,
        icon: input.icon,
        ...(input.image ? { image_url: up?.url ?? null } : {}),
      }
      const goal = input.goal && {
        metric: input.goal.metric,
        target: input.goal.target,
        mode_id: input.goal.modeId,
        season_id: input.goal.seasonId,
      }
      const { data, error } = existing
        ? await supabase.from('achievements').update({ ...fields, ...goal }).eq('id', id).select('id')
        : await supabase.from('achievements').insert({ id, ...fields, ...goal! }).select('id')
      if (error || !data.length) {
        await removeFile(up?.path ?? null)
        return fail(error ? dbErrorMessage(error, 'Could not save it. Check the fields and try again.', TAKEN) : GONE)
      }
      if (input.image) await removeFile(storagePath(existing?.imageUrl ?? null))
      return { ok: true }
    })

  const setActive = (a: AdminAchievement, active: boolean) =>
    run(async () => {
      const { data, error } = await supabase.from('achievements').update({ active }).eq('id', a.id).select('id')
      if (error) return fail(dbErrorMessage(error))
      return data.length ? { ok: true } : fail(GONE)
    })

  /** Refused by the database while anyone has it. */
  const remove = (a: AdminAchievement) =>
    run(async () => {
      const { data, error } = await supabase.from('achievements').delete().eq('id', a.id).select('id')
      if (error) return fail(dbErrorMessage(error))
      if (!data.length) return fail(GONE)
      await removeFile(storagePath(a.imageUrl))
      return { ok: true }
    })

  /** Gives a by-hand achievement to a player, or takes it back. */
  const byHand = (give: boolean, a: AdminAchievement, userId: string, reason: string) =>
    run(async () => {
      const { error } = await supabase.rpc(give ? 'admin_grant_achievement' : 'admin_revoke_achievement', {
        p_user_id: userId,
        p_achievement_id: a.id,
        p_reason: reason.trim(),
      })
      return error ? fail(dbErrorMessage(error)) : { ok: true }
    })

  /** One call per value; each recalculates everyone. Stops at the first error and reloads what did save. */
  const saveRules = (changes: { key: string; points: number }[]) =>
    run(async () => {
      for (const c of changes) {
        const { error } = await supabase.rpc('admin_set_xp_rule', { p_key: c.key, p_points: c.points })
        if (error) {
          await load()
          return fail(dbErrorMessage(error, 'Not every value was saved. Check them and try again.'))
        }
      }
      return { ok: true }
    })

  return { achievements, rules, modes, seasons, loading, failed, busy, xpFor, save, setActive, remove, byHand, saveRules }
}

export type AchievementAdmin = ReturnType<typeof useAchievementAdmin>
