import { computed, ref, shallowRef, watch } from 'vue'
import { supabase } from '@/lib/supabase'
import { playerName } from '@/lib/players'
import { searchSite, type SearchPlayer, type SearchResults } from '@/lib/siteSearch'
import { useAuthStore } from '@/stores/auth'

/**
 * The site search's data: every team and player, loaded the first time the search opens and matched
 * in the browser (instant, and able to forgive typos). Shared by the whole app and refreshed when it
 * is opened after a few minutes or after signing in or out (Discord names are only sent to
 * signed-in viewers).
 */
const PAGE = 60
const STALE_MS = 5 * 60_000

const index = shallowRef<SearchResults | null>(null)
const loading = ref(false)
const error = ref<string | null>(null)
let loadedAt = 0
let loadedFor: boolean | null = null
let run = 0

const playerPage = (offset: number) => supabase.rpc('player_directory', { p_limit: PAGE, p_offset: offset })

async function loadPlayers(): Promise<SearchPlayer[]> {
  const first = await playerPage(0)
  if (first.error) throw first.error
  const total = Number(first.data[0]?.total_count ?? 0)
  const offsets = Array.from({ length: Math.max(0, Math.ceil(total / PAGE) - 1) }, (_, i) => (i + 1) * PAGE)
  const rest = await Promise.all(offsets.map(playerPage))
  const byId = new Map<string, SearchPlayer>()
  for (const page of [first, ...rest]) {
    if (page.error) throw page.error
    for (const r of page.data) {
      byId.set(r.id, {
        id: r.id,
        name: playerName({ discordUsername: r.discord_username, activisionId: r.activision_id }),
        discordUsername: r.discord_username,
        activisionId: r.activision_id,
        avatarUrl: r.avatar_url,
        callingCard: r.calling_card,
        team: r.team_name && r.team_tag ? { name: r.team_name, tag: r.team_tag } : null,
      })
    }
  }
  return [...byId.values()]
}

async function loadTeams() {
  const { data, error: err } = await supabase
    .from('teams')
    .select('id, name, tag, logo_url, season:seasons!inner(name, status)')
    .neq('status', 'removed')
    .order('name')
  if (err) throw err
  return data.map((t) => ({
    id: t.id,
    name: t.name,
    tag: t.tag,
    logoUrl: t.logo_url,
    pastSeason: t.season.status === 'complete' ? t.season.name : null,
  }))
}

export function useSiteSearch() {
  const auth = useAuthStore()
  const query = ref('')

  /** Load the list if it's missing, old, or was loaded for the other sign-in state. */
  async function prepare() {
    const signedIn = auth.isSignedIn
    const sameViewer = loadedFor === signedIn
    if (sameViewer && (loading.value || (index.value && Date.now() - loadedAt < STALE_MS))) return
    // Never show a signed-in list to someone who has signed out.
    if (!sameViewer) index.value = null
    loadedFor = signedIn
    const mine = ++run
    loading.value = true
    error.value = null
    try {
      const [teams, players] = await Promise.all([loadTeams(), loadPlayers()])
      if (mine !== run) return
      index.value = { teams, players }
      loadedAt = Date.now()
    } catch {
      if (mine === run && !index.value) error.value = 'Search could not load.'
    } finally {
      if (mine === run) loading.value = false
    }
  }
  watch(() => auth.isSignedIn, () => index.value && void prepare())

  const results = computed<SearchResults>(() =>
    index.value && query.value.trim() ? searchSite(query.value, index.value) : { teams: [], players: [] },
  )
  return { query, results, ready: computed(() => index.value !== null), loading, error, prepare }
}
