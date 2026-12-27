<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { Search } from 'lucide-vue-next'
import PageHeader from '@/components/layout/PageHeader.vue'
import PlayerRow from '@/components/players/PlayerRow.vue'
import PlayerTile from '@/components/players/PlayerTile.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import UiPagination from '@/components/ui/UiPagination.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import { usePlayerDirectory, type DirectoryPlayer } from '@/composables/useDirectory'
import { usePlayerFacts } from '@/composables/usePlayerFacts'
import { useReady } from '@/composables/useReady'
import { inFilter, listPlayers, rankChoices, type DirectoryFilter, type DirectoryRank, type DirectorySort } from '@/lib/playerDirectory'
import { PAGE_SIZE } from '@/lib/players'
import { rankLabel } from '@/lib/validation/profile'
import { useAuthStore } from '@/stores/auth'

const SORTS: { value: DirectorySort; label: string }[] = [
  { value: 'level', label: 'Highest level' },
  { value: 'kd', label: 'Best K/D this season' },
  { value: 'name', label: 'Name, A to Z' },
]

const auth = useAuthStore()
const { players, loading, error } = usePlayerDirectory()
const { facts, minMaps, loading: factsLoading } = usePlayerFacts(computed(() => players.value.map((p) => p.id)))
const ready = useReady(() => loading.value || factsLoading.value)

const search = ref('')
const filter = ref<DirectoryFilter>('all')
const sort = ref<DirectorySort>('level')
const rank = ref<DirectoryRank>('')
const page = ref(0)
const list = computed(() => listPlayers(players.value, facts.value, { search: search.value, filter: filter.value, rank: rank.value, sort: sort.value, minMaps: minMaps.value }))
const shown = computed(() => list.value.slice(page.value * PAGE_SIZE, (page.value + 1) * PAGE_SIZE))
const pages = computed(() => Math.max(1, Math.ceil(list.value.length / PAGE_SIZE)))
watch([search, filter, rank, sort], () => (page.value = 0))
watch(page, () => scrollTo({ top: 0 }))

// The pills and the rank filter narrow each other, so both counts match the list you get.
const ranks = computed(() => {
  const list = rankChoices(players.value.filter((p) => inFilter(p, filter.value)), facts.value)
  // Keep the picked rank listed even when nobody in this pill has it.
  return list.some((r) => r.value === rank.value) ? list : [...list, ...rankChoices(players.value, facts.value).filter((r) => r.value === rank.value).map((r) => ({ ...r, label: r.label.replace(/\(\d+\)$/, '(0)') }))]
})
const tabs = computed(() =>
  ([['all', 'All'], ['team', 'On a team'], ['free', 'Free agents']] as const).map(([value, label]) => ({
    value,
    label,
    count: listPlayers(players.value, facts.value, { search: '', filter: value, rank: rank.value, sort: 'name', minMaps: 0 }).length,
  })),
)
const detail = (p: DirectoryPlayer) => {
  const rank = facts.value.get(p.id)?.rank
  return [p.team?.name ?? (p.isFreeAgent ? 'Free agent' : 'No team'), rank ? rankLabel(rank) : null].filter(Boolean).join(' · ')
}
</script>

<template>
  <div>
    <PageHeader art="crowd" compact eyebrow="League" title="Players" :description="`${players.length} players registered for HSL.`" :pending="!ready || !!error" />
    <div class="mx-auto max-w-7xl px-4 py-5 sm:px-6">
      <UiLoadGate :ready="ready" label="Loading players…">
        <p v-if="error" role="alert" class="text-loss">{{ error }}</p>
        <template v-else>
          <div class="mb-4 grid grid-cols-1 gap-3 sm:grid-cols-[1fr_12rem_14rem]" role="search">
            <UiInput v-model="search" label="Search players" :placeholder="auth.isSignedIn ? 'Discord name, Activision ID or team' : 'Activision ID or team'" hide-label>
              <template #prefix><Search class="size-4" aria-hidden="true" /></template>
            </UiInput>
            <UiSelect v-model="rank" label="Rank" hide-label :options="ranks" />
            <UiSelect v-model="sort" label="Sort by" hide-label :options="SORTS" :disabled="!!search.trim()" />
          </div>
          <UiTabs v-model="filter" :tabs="tabs" label="Filter players" variant="pill">
            <UiEmptyState v-if="!list.length" :title="search ? 'No players match' : 'No players here'" :description="search ? 'Try another name, or a different filter.' : 'Nobody fits this filter right now.'" />
            <template v-else>
              <ul class="flex flex-col gap-2 sm:hidden" aria-label="Players">
                <li v-for="p in shown" :key="p.id">
                  <PlayerRow :id="p.id" :name="p.name" :avatar-url="p.avatarUrl" :card="p.callingCard" :detail="detail(p)" :facts="facts.get(p.id)" show-level />
                </li>
              </ul>
              <ul class="hidden grid-cols-3 gap-3 sm:grid lg:grid-cols-5" aria-label="Players">
                <li v-for="p in shown" :key="p.id" class="min-w-0"><PlayerTile :player="p" :facts="facts.get(p.id)" /></li>
              </ul>
              <UiPagination v-model="page" class="mt-6" :pages="pages" :total="list.length" label="Player pages" />
            </template>
          </UiTabs>
        </template>
      </UiLoadGate>
    </div>
  </div>
</template>
