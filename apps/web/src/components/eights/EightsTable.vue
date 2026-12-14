<script setup lang="ts">
import { computed, ref } from 'vue'
import RowArt from '@/components/cards/RowArt.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiButton from '@/components/ui/UiButton.vue'
import EightsTierMark from './EightsTierMark.vue'
import type { EightsLeader } from '@/composables/useEights'
import type { EightsFace } from '@/lib/eightsFaces'
import { DEFAULT_EIGHTS_SORT, nextEightsSort, sortEightsRows, type EightsSort, type EightsSortKey } from '@/lib/eightsLeaderboard'
import type { Tier } from '@/lib/eightsTiers'
import { shortGamertag } from '@/lib/players'

/**
 * The 8s leaderboard. `rows` come in Elo order, and # stays that rank whatever the sort. It opens
 * with the first 12 plus the viewer's own row.
 */
const props = defineProps<{
  rows: readonly EightsLeader[]
  face: (name: string) => EightsFace | null
  tier: (userId: string) => Tier | null
  me?: string | null
}>()

const FIRST = 12
const showAll = ref(false)
const sort = ref<EightsSort>({ ...DEFAULT_EIGHTS_SORT })
const ranks = computed(() => new Map(props.rows.map((r, i) => [r.user_id, i + 1])))
const shown = computed(() =>
  sortEightsRows(props.rows, sort.value)
    .filter((r, i) => showAll.value || i < FIRST || r.user_id === props.me)
    .map((r) => ({ ...r, rank: ranks.value.get(r.user_id)!, face: props.face(r.name) })),
)
const columns: { key: EightsSortKey; label: string; class: string }[] = [
  { key: 'rating', label: 'Elo', class: '' },
  { key: 'win_pct', label: 'Win %', class: 'hidden sm:table-cell' },
  { key: 'wl', label: 'W–L', class: 'pr-3 sm:pr-4' },
]
const ariaSort = (key: EightsSortKey) => (sort.value.key !== key ? undefined : sort.value.dir === 'asc' ? 'ascending' : 'descending')
const arrow = (key: EightsSortKey) => (sort.value.key !== key ? '' : sort.value.dir === 'asc' ? '↑' : '↓')
const sortBy = (key: EightsSortKey) => (sort.value = nextEightsSort(sort.value, key))
</script>

<template>
  <div>
    <div class="chamfer relative overflow-hidden border border-line bg-surface">
      <table class="w-full">
        <caption class="sr-only">8s leaderboard, ranked by Elo; column headers sort the table</caption>
        <thead>
          <tr class="border-b border-line">
            <th scope="col" class="eyebrow w-11 py-3 pr-1 pl-3 text-center text-muted sm:w-14">#</th>
            <th scope="col" class="px-2 py-1 text-left" :aria-sort="ariaSort('name')">
              <button type="button" class="eyebrow py-2 hover:text-text" :class="sort.key === 'name' ? 'text-text' : 'text-muted'" @click="sortBy('name')">Player <span aria-hidden="true">{{ arrow('name') }}</span></button>
            </th>
            <th v-for="c in columns" :key="c.key" scope="col" class="px-2 py-1 text-right sm:px-3" :class="c.class" :aria-sort="ariaSort(c.key)">
              <button type="button" class="eyebrow py-2 hover:text-text" :class="sort.key === c.key ? 'text-text' : 'text-muted'" @click="sortBy(c.key)"><span aria-hidden="true">{{ arrow(c.key) }}</span> {{ c.label }}</button>
            </th>
          </tr>
        </thead>
        <tbody>
          <tr
            v-for="r in shown"
            :key="r.user_id"
            class="group border-b border-line last:border-b-0 hover:bg-surface-2"
            :class="me === r.user_id ? 'bg-surface-2 shadow-[inset_3px_0_0_var(--color-text)]' : ''"
          >
            <td class="tnum py-2 pr-1 pl-3 text-center text-lg font-bold" :class="r.rank > 3 ? 'text-muted' : ''">{{ r.rank }}</td>
            <td class="relative isolate w-full max-w-0 overflow-hidden px-2 py-2">
              <RowArt :card="r.face?.callingCard" :avatar-url="r.face?.avatarUrl" />
              <span class="flex min-h-11 items-center gap-3">
                <UiAvatar :src="r.face?.avatarUrl" :name="r.name" size="md" decorative />
                <span class="min-w-0">
                  <RouterLink :to="`/players/${r.user_id}`" :title="r.name" class="block truncate font-heading text-lg leading-tight underline-offset-4 [text-shadow:0_1px_3px_rgb(0_0_0/0.9)] group-hover:underline">{{ shortGamertag(r.name) }}</RouterLink>
                  <EightsTierMark :tier="tier(r.user_id)" />
                  <span v-if="me === r.user_id" class="ml-2 hidden text-xs text-muted sm:inline">You</span>
                </span>
              </span>
            </td>
            <td class="tnum px-2 text-right text-lg font-bold sm:px-3 sm:text-xl">{{ r.rating }}</td>
            <td class="tnum hidden px-3 text-right text-sm text-muted sm:table-cell">{{ r.win_pct }}%</td>
            <td class="tnum pr-3 pl-2 text-right text-sm text-muted sm:pr-4">{{ r.wins }}–{{ r.losses }}</td>
          </tr>
        </tbody>
      </table>
    </div>
    <UiButton v-if="rows.length > FIRST" variant="secondary" block class="mt-3" :aria-expanded="showAll" @click="showAll = !showAll">
      {{ showAll ? 'Show fewer' : `Show all ${rows.length} players` }}
    </UiButton>
  </div>
</template>
