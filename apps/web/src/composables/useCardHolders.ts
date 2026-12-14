import { computed, ref } from 'vue'
import { supabase } from '@/lib/supabase'
import { playerName } from '@/lib/players'

export interface CardAccount {
  id: string
  name: string
  activisionId: string | null
  teamTag: string | null
}

/** Control center: who can use each exclusive calling card (Admin and Staff; RLS re-checks). */
export function useCardHolders() {
  const accounts = ref<CardAccount[]>([])
  const rows = ref<{ card_id: string; user_id: string }[]>([])
  const loading = ref(true)
  const error = ref<string | null>(null)
  const busy = ref(false)

  async function loadRows() {
    const { data, error: e } = await supabase.from('calling_card_holders').select('card_id, user_id').order('created_at')
    if (data) rows.value = data
    return e
  }
  async function load() {
    const [people, e] = await Promise.all([
      supabase.from('profiles').select('id, discord_username, activision_id, members:team_members(left_at, is_emergency, team:teams(tag, status))'),
      loadRows(),
    ])
    accounts.value = (people.data ?? [])
      .map((p) => ({
        id: p.id,
        name: playerName({ discordUsername: p.discord_username, activisionId: p.activision_id }),
        activisionId: p.activision_id,
        teamTag: p.members.find((m) => !m.left_at && !m.is_emergency && m.team?.status !== 'removed')?.team?.tag ?? null,
      }))
      .sort((a, b) => a.name.localeCompare(b.name, undefined, { sensitivity: 'base' }))
    error.value = e || people.error ? 'Who holds each exclusive card could not be loaded. Refresh the page.' : null
    loading.value = false
  }
  void load()

  const byId = computed(() => new Map(accounts.value.map((a) => [a.id, a])))
  const holdersOf = (cardId: string): CardAccount[] =>
    rows.value.filter((r) => r.card_id === cardId).map((r) => byId.value.get(r.user_id) ?? { id: r.user_id, name: 'Unknown player', activisionId: null, teamTag: null })

  async function run(write: () => PromiseLike<{ data: unknown[] | null; error: unknown }>): Promise<boolean> {
    busy.value = true
    const { data, error: e } = await write()
    await loadRows()
    busy.value = false
    return !e && !!data?.length
  }
  const give = (cardId: string, userId: string) =>
    run(() => supabase.from('calling_card_holders').insert({ card_id: cardId, user_id: userId }).select('id'))
  const takeBack = (cardId: string, userId: string) =>
    run(() => supabase.from('calling_card_holders').delete().eq('card_id', cardId).eq('user_id', userId).select('id'))

  return { accounts, holdersOf, loading, error, busy, give, takeBack }
}
