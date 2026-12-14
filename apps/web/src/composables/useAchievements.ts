import { onMounted, ref, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'
import { pinnedIds, type Achievement, type LevelInfo, type Rarity } from '@/lib/achievements'

type XpRow = { level: number; xp: number; level_xp: number; level_needs: number | null }
const toLevel = (rows: XpRow[] | null): LevelInfo | null => {
  const r = rows?.[0]
  return r ? { level: r.level, xp: r.xp, into: r.level_xp, needs: r.level_needs } : null
}

/** A player's level and how far into it they are; null when it couldn't be read. */
export function useLevelInfo(userId: MaybeRefOrGetter<string | null | undefined>) {
  const level = ref<LevelInfo | null>(null)
  const loading = ref(true)
  async function load() {
    const id = toValue(userId)
    const data = id ? (await supabase.rpc('player_xp', { p_user_id: id })).data : null
    if (id !== toValue(userId)) return
    level.value = toLevel(data)
    loading.value = false
  }
  watch(
    () => toValue(userId),
    () => {
      loading.value = true
      void load()
    },
    { immediate: true },
  )
  return { level, loading, reload: load }
}

/** A player's achievements (with progress) and level. Check `failed` before saying they have none. */
export function useAchievements(userId: MaybeRefOrGetter<string | null | undefined>) {
  const achievements = ref<Achievement[]>([])
  const level = ref<LevelInfo | null>(null)
  const loading = ref(true)
  const failed = ref(false)

  async function load() {
    const id = toValue(userId)
    failed.value = false
    if (!id) {
      loading.value = false
      return
    }
    loading.value = true
    const [list, xp] = await Promise.all([
      supabase.rpc('achievements_for', { p_user_id: id }),
      supabase.rpc('player_xp', { p_user_id: id }),
    ])
    if (id !== toValue(userId)) return
    failed.value = !!list.error
    if (list.data) {
      achievements.value = list.data.map((a) => ({
        id: a.id,
        name: a.name,
        description: a.description,
        metric: a.metric,
        target: Number(a.target),
        rarity: a.rarity as Rarity,
        icon: a.icon,
        // The generated types don't know these can be null.
        imageUrl: a.image_url as string | null,
        active: a.active,
        sortOrder: a.sort_order,
        xp: a.xp,
        progress: Number(a.progress),
        unlockedAt: a.unlocked_at as string | null,
        pinned: a.pinned_position as number | null,
      }))
    }
    level.value = toLevel(xp.data)
    loading.value = false
  }
  watch(
    () => toValue(userId),
    () => {
      achievements.value = []
      level.value = null
      void load()
    },
    { immediate: true },
  )

  // Pins show right away and save in the background, one save at a time, so quick clicks send only the latest list.
  let queued: string[] | null = null
  let saving = false
  /** Saves the signed-in player's showcase. Resolves to an error message, or null. */
  async function savePins(ids: string[]): Promise<string | null> {
    achievements.value = achievements.value.map((a) => {
      const i = ids.indexOf(a.id)
      return { ...a, pinned: i < 0 ? null : i + 1 }
    })
    queued = ids
    if (saving) return null
    saving = true
    let message: string | null = null
    while (queued) {
      const next: string[] = queued
      queued = null
      const { error } = await supabase.rpc('set_pinned_achievements', { p_ids: next })
      message = error ? dbErrorMessage(error, "Couldn't save your showcase. Please try again.") : null
    }
    saving = false
    if (message) await load()
    return message
  }

  return { achievements, level, loading, failed, pins: () => pinnedIds(achievements.value), savePins }
}

export interface XpRule {
  key: string
  label: string
  points: number
}

/** What gives XP, in display order (Admins can change the points). */
export function useXpRules() {
  const rules = ref<XpRule[]>([])
  const loading = ref(true)
  onMounted(async () => {
    const { data } = await supabase.from('xp_rules').select('key, label, points').gt('points', 0).order('sort_order')
    rules.value = data ?? []
    loading.value = false
  })
  return { rules, loading }
}

/** Just a player's level, for small badges. Loads once the player is known (so a menu has it before it opens); `refresh()` reads it again. */
export function usePlayerLevel(userId: MaybeRefOrGetter<string | null | undefined>) {
  const level = ref<number | null>(null)
  async function refresh() {
    const id = toValue(userId)
    if (!id) return
    const { data, error } = await supabase.from('player_progress').select('level').eq('user_id', id).maybeSingle()
    if (id === toValue(userId) && !error) level.value = data?.level ?? 1
  }
  watch(
    () => toValue(userId),
    () => {
      level.value = null
      void refresh()
    },
    { immediate: true },
  )
  return { level, refresh }
}
