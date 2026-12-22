import { ref } from 'vue'
import { supabase } from '@/lib/supabase'
import type { Database } from '@/types/database'

const SEASON_COLUMNS =
  'id, name, status, starts_on, max_roster, max_starters, max_subs, roster_lock_at, match_nights, match_time, team_scheduling, play_by_time, regular_best_of, timezone, playoff_teams, regular_weeks, playoffs_start_at'

export type ActiveSeason = Pick<
  Database['public']['Tables']['seasons']['Row'],
  | 'id'
  | 'name'
  | 'status'
  | 'starts_on'
  | 'max_roster'
  | 'max_starters'
  | 'max_subs'
  | 'roster_lock_at'
  | 'playoffs_start_at'
  | 'match_nights'
  | 'match_time'
  | 'team_scheduling'
  | 'play_by_time'
  | 'regular_best_of'
  | 'timezone'
  | 'playoff_teams'
  | 'regular_weeks'
>

const fetchSeason = () =>
  supabase.from('seasons').select(SEASON_COLUMNS).in('status', ['signups', 'regular', 'playoffs']).maybeSingle()

/**
 * Nearly every page starts with the running season, so main.ts asks for it before the page's own code
 * has arrived, and everything loading in the first seconds shares that one answer.
 */
const SHARE_MS = 10_000
let first: { at: number; answer: Promise<Awaited<ReturnType<typeof fetchSeason>>> } | null = null

export function primeActiveSeason() {
  first = { at: Date.now(), answer: Promise.resolve(fetchSeason()) }
}

/** For a page's first load. Anything that reloads the season itself must ask again (useActiveSeason().reload()). */
export async function firstActiveSeason() {
  if (first && Date.now() - first.at < SHARE_MS) {
    const answer = await first.answer
    if (!answer.error) return answer
  }
  return await fetchSeason()
}

/** The season in signups, regular season or playoffs (at most one exists). */
export function useActiveSeason() {
  const season = ref<ActiveSeason | null>(null)
  const loading = ref(true)
  const error = ref<string | null>(null)

  async function load(ask: () => ReturnType<typeof firstActiveSeason> = async () => await fetchSeason()) {
    loading.value = true
    const { data, error: err } = await ask()
    season.value = data
    error.value = err ? 'Could not load the current season.' : null
    loading.value = false
  }

  void load(firstActiveSeason)
  return { season, loading, error, reload: () => load() }
}
