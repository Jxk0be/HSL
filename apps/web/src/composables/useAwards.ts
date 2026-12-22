import { computed, ref, toValue, watch, type MaybeRefOrGetter } from 'vue'
import { supabase } from '@/lib/supabase'
import { dbErrorMessage } from '@/lib/errors'
import type { AwardBallots, AwardCategory, AwardsPage, AwardWinner, MyBallot } from '@/lib/awards'
import { useAuthStore } from '@/stores/auth'
import type { Database } from '@/types/database'

export type AwardSeason = Database['public']['Functions']['award_seasons']['Returns'][number]
export type AwardOption = Database['public']['Functions']['admin_award_options']['Returns'][number]
type Result = { ok: true } | { ok: false; message: string }
const result = (error: Parameters<typeof dbErrorMessage>[0] | null): Result => (error ? { ok: false, message: dbErrorMessage(error) } : { ok: true })

/** Seasons with awards, newest first (Staff also get the ones being set up). */
export function useAwardSeasons() {
  const auth = useAuthStore()
  const seasons = ref<AwardSeason[]>([])
  const loading = ref(true)
  async function load() {
    const { data } = await supabase.rpc('award_seasons')
    seasons.value = data ?? []
    loading.value = false
  }
  watch(() => auth.user?.id, () => void load(), { immediate: true })
  return { seasons, loading, reload: load }
}

/** One season's awards and, signed in, the viewer's own ballot. */
export function useSeasonAwards(seasonId: MaybeRefOrGetter<string | null | undefined>) {
  const auth = useAuthStore()
  const page = ref<AwardsPage | null>(null)
  const ballot = ref<MyBallot | null>(null)
  const loading = ref(true)
  const failed = ref(false)
  const saving = ref(false)

  async function load() {
    const id = toValue(seasonId)
    const me = auth.user?.id
    if (!id) {
      page.value = null
      ballot.value = null
      loading.value = false
      return
    }
    const [p, b] = await Promise.all([
      supabase.rpc('season_awards_page', { p_season_id: id }),
      me ? supabase.rpc('my_award_ballot', { p_season_id: id }) : null,
    ])
    if (id !== toValue(seasonId) || me !== auth.user?.id) return
    failed.value = Boolean(p.error || b?.error)
    if (!failed.value) {
      page.value = p.data as unknown as AwardsPage | null
      ballot.value = (b?.data ?? null) as unknown as MyBallot | null
    }
    loading.value = false
  }
  watch(
    [() => toValue(seasonId), () => auth.user?.id],
    () => {
      loading.value = true
      void load()
    },
    { immediate: true },
  )

  async function save(nomineeIds: string[]): Promise<Result> {
    const id = toValue(seasonId)
    if (!id) return { ok: false, message: 'No season is running.' }
    saving.value = true
    const { error } = await supabase.rpc('save_award_ballot', {
      p_season_id: id,
      p_nominee_ids: nomineeIds,
      // The page tells voters so (AwardsView). Never send this from a page that doesn't.
      p_admins_can_see: true,
    })
    await load()
    saving.value = false
    return result(error)
  }
  return { page, ballot, loading, failed, saving, save, reload: load }
}

/** Admins only (the database checks): the running count and every ballot. Null when it failed. */
export async function loadAwardBallots(seasonId: string): Promise<AwardBallots | null> {
  const { data } = await supabase.rpc('admin_award_ballots', { p_season_id: seasonId })
  return data as unknown as AwardBallots | null
}

/** Awards won: one season's, one player's, or every one. A failed read shows none. */
export function useAwardWinners(filter: { userId?: MaybeRefOrGetter<string | null>; seasonId?: MaybeRefOrGetter<string | null> } = {}) {
  const winners = ref<AwardWinner[]>([])
  const loading = ref(true)
  watch(
    [() => toValue(filter.userId), () => toValue(filter.seasonId)],
    async ([user, season]) => {
      // Asked for one player or season that isn't known yet.
      if (user === null || season === null) return
      loading.value = true
      const { data } = await supabase.rpc('award_winners', { p_user: user, p_season_id: season })
      if (user !== toValue(filter.userId) || season !== toValue(filter.seasonId)) return
      winners.value = data ?? []
      loading.value = false
    },
    { immediate: true },
  )
  return { winners, loading }
}

/** For the dashboard: voting is open and the signed-in player can still send in a ballot. */
export function useAwardsTodo() {
  const { seasons } = useAwardSeasons()
  const open = computed(() => seasons.value.find((s) => s.status === 'open')?.season_id ?? null)
  const { ballot } = useSeasonAwards(open)
  return computed(() => Boolean(open.value && ballot.value && !ballot.value.problem && !ballot.value.saved_at))
}

/** Control center → Season awards. */
export function useAwardsAdmin() {
  const busy = ref(false)
  async function run(call: () => PromiseLike<{ error: Parameters<typeof dbErrorMessage>[0] | null }>): Promise<Result> {
    busy.value = true
    const { error } = await call()
    busy.value = false
    return result(error)
  }
  return {
    busy,
    prepare: (season: string) => run(() => supabase.rpc('admin_awards_prepare', { p_season_id: season })),
    open: (season: string) => run(() => supabase.rpc('admin_awards_open', { p_season_id: season })),
    add: (season: string, category: AwardCategory, key: string, reason: string) =>
      run(() => supabase.rpc('admin_award_add', { p_season_id: season, p_category: category, p_player_key: key, p_reason: reason })),
    remove: (nominee: string, reason: string) => run(() => supabase.rpc('admin_award_remove', { p_nominee_id: nominee, p_reason: reason })),
    breakTie: (nominees: string[], reason: string) =>
      run(() => supabase.rpc('admin_award_break_tie', { p_nominee_ids: nominees, p_reason: reason })),
    /** People who could still be nominated. Null when it failed. */
    async options(season: string, category: AwardCategory): Promise<AwardOption[] | null> {
      const { data } = await supabase.rpc('admin_award_options', { p_season_id: season, p_category: category })
      return data
    },
  }
}
