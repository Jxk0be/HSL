<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { Plus, Search } from 'lucide-vue-next'
import CardBackdrop from '@/components/cards/CardBackdrop.vue'
import LevelBadge from '@/components/achievements/LevelBadge.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import { usePlayerDirectory, type DirectoryPlayer } from '@/composables/useDirectory'
import { usePlayerFacts } from '@/composables/usePlayerFacts'
import { useReady } from '@/composables/useReady'
import { useAuthStore } from '@/stores/auth'
import { formatKd } from '@/lib/leaderboard'
import { inFilter, listPlayers, type DirectoryFilter, type DirectorySort } from '@/lib/playerDirectory'
import { shortGamertag } from '@/lib/players'

/**
 * Every player to pick from on the compare page, best K/D this season first, 50 at a time. Picking
 * fills the empty slot (Player 1 first). The players already picked are left out.
 */
const props = defineProps<{ picked: (string | null)[]; target: 'Player 1' | 'Player 2' }>()
const emit = defineEmits<{ pick: [id: string] }>()

const COMPARE_PAGE = 50

const auth = useAuthStore()
const { players, loading, error } = usePlayerDirectory()
const { facts, minMaps, loading: factsLoading } = usePlayerFacts(computed(() => players.value.map((p) => p.id)))
const ready = useReady(() => loading.value || factsLoading.value)

const SORTS = [
  { value: 'kd', label: 'K/D' },
  { value: 'level', label: 'Level' },
  { value: 'name', label: 'Name' },
] as const satisfies readonly { value: DirectorySort; label: string }[]
const sort = ref<DirectorySort>('kd')
const filter = ref<DirectoryFilter>('all')
const search = ref('')
const count = ref(COMPARE_PAGE)
watch([sort, filter, search], () => (count.value = COMPARE_PAGE))

const pickable = computed(() => players.value.filter((p) => !props.picked.includes(p.id)))
/** Free agents is there for captains looking for players. */
const FILTERS = computed(() =>
  ([['all', 'All'], ['team', 'On a team'], ['free', 'Free agents']] as const).map(([value, label]) => ({
    value,
    label,
    count: pickable.value.filter((p) => inFilter(p, value)).length,
  })),
)
const list = computed(() =>
  listPlayers(pickable.value, facts.value, { search: search.value, filter: filter.value, sort: sort.value, minMaps: minMaps.value }),
)
const shown = computed(() => list.value.slice(0, count.value))
const left = computed(() => list.value.length - shown.value.length)

const detail = (p: DirectoryPlayer) => {
  const s = facts.value.get(p.id)?.season
  return [p.team?.name ?? (p.isFreeAgent ? 'Free agent' : 'No team'), s ? `${s.maps} ${s.maps === 1 ? 'map' : 'maps'} this season` : null].filter(Boolean).join(' · ')
}
</script>

<template>
  <section aria-labelledby="compare-list-title">
    <div class="flex flex-wrap items-end justify-between gap-3">
      <h2 id="compare-list-title" class="eyebrow-line text-muted">Pick {{ target }}</h2>
      <p v-if="ready && !error" class="tnum text-xs text-muted">{{ list.length }} players</p>
    </div>
    <UiLoadGate :ready="ready" size="panel" label="Loading players…" class="mt-3">
      <p v-if="error" role="alert" class="text-loss">{{ error }}</p>
      <template v-else>
        <div class="mb-3 grid grid-cols-1 gap-3 sm:grid-cols-[minmax(0,1fr)_auto] sm:items-center" role="search">
          <UiInput v-model="search" label="Filter the list" :placeholder="auth.isSignedIn ? 'Discord name, Activision ID or team' : 'Activision ID or team'" hide-label>
            <template #prefix><Search class="size-4" aria-hidden="true" /></template>
          </UiInput>
          <UiTabs v-model="sort" :tabs="SORTS" label="Sort players by" variant="pill" />
        </div>
        <UiTabs v-model="filter" :tabs="FILTERS" label="Show players" variant="pill" class="mb-3" />

        <UiEmptyState
          v-if="!shown.length"
          :title="search ? 'No players match' : filter === 'free' ? 'No free agents right now' : 'No players here'"
          :description="search ? 'Try another name or team, or a different filter.' : 'Nobody fits this filter right now.'"
        />
        <template v-else>
          <ul class="grid grid-cols-1 gap-2 sm:grid-cols-2 lg:grid-cols-3" aria-label="Players">
            <li v-for="p in shown" :key="p.id" class="min-w-0">
              <CardBackdrop
                :card="p.callingCard"
                still
                class="chamfer chamfer-sm flex h-full items-center gap-3 border border-line px-3 py-2.5 hover:border-muted hover:[--chamfer-line:var(--color-muted)]"
                :class="p.callingCard ? '' : 'bg-surface'"
              >
                <span v-if="p.callingCard" class="pointer-events-none absolute inset-y-0 right-0 -z-10 w-40 bg-gradient-to-l from-black/85 to-transparent" aria-hidden="true" />
                <UiAvatar :src="p.avatarUrl" :name="p.name" size="md" decorative />
                <div class="min-w-0 flex-1">
                  <p class="flex items-center gap-2 font-semibold">
                    <button
                      type="button"
                      class="min-w-0 truncate text-left after:absolute after:inset-0 after:z-[1] focus-visible:outline-none focus-visible:after:shadow-[inset_0_0_0_2px_var(--color-accent)]"
                      :aria-label="`Pick ${p.name} as ${target}`"
                      @click="emit('pick', p.id)"
                    >{{ shortGamertag(p.name) }}</button>
                    <LevelBadge v-if="facts.get(p.id)" :level="facts.get(p.id)!.level" size="sm" />
                  </p>
                  <p class="truncate text-xs text-text/75">{{ detail(p) }}</p>
                </div>
                <p v-if="facts.get(p.id)?.season" class="shrink-0 text-right [text-shadow:0_1px_8px_rgb(0_0_0/0.9)]">
                  <span class="tnum block font-bold">{{ formatKd(facts.get(p.id)!.season!.kd) }}</span>
                  <span class="block text-xs text-text/75">K/D</span>
                </p>
                <Plus class="size-4 shrink-0 text-muted" aria-hidden="true" />
              </CardBackdrop>
            </li>
          </ul>
          <div v-if="left > 0" class="mt-4 flex justify-center">
            <UiButton variant="secondary" @click="count += COMPARE_PAGE">Load {{ Math.min(left, COMPARE_PAGE) }} more</UiButton>
          </div>
        </template>
      </template>
    </UiLoadGate>
  </section>
</template>
