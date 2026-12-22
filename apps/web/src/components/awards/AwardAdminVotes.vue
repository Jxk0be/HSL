<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useDocumentVisibility, useIntervalFn } from '@vueuse/core'
import UiLoader from '@/components/ui/UiLoader.vue'
import { loadAwardTotals } from '@/composables/useAwards'
import { awardStandings, voteText, type AwardTotals, type AwardGroup } from '@/lib/awards'
import { shortGamertag } from '@/lib/players'

/** Admins only (the database checks): who is ahead in each award, also while voting is open. Never who picked whom. */
const props = defineProps<{ seasonId: string; groups: AwardGroup[]; live: boolean; savedAt: string | null }>()

/** null while loading or after a failed first load. */
const data = ref<AwardTotals | null>(null)
const failed = ref(false)
async function load() {
  const r = await loadAwardTotals(props.seasonId)
  failed.value = !r
  // A failed refresh keeps the last numbers.
  if (r) data.value = r
}
// Also right after the Admin's own ballot is saved, and when voting closes.
watch([() => props.savedAt, () => props.live], load, { immediate: true })
const visibility = useDocumentVisibility()
useIntervalFn(() => {
  if (props.live && visibility.value === 'visible') void load()
}, 20_000)

const title = (g: AwardGroup) => [g.divisionName, g.label].filter(Boolean).join(' ')
const awards = computed(() =>
  data.value ? props.groups.map((g) => ({ key: g.key, title: title(g), voted: data.value!.voted[g.key] ?? 0, rows: awardStandings(g, data.value!) })) : [],
)
</script>

<template>
  <section id="admin" aria-labelledby="aw-admin" class="flex scroll-mt-20 flex-col gap-8 border-t border-line pt-8">
    <div>
      <h2 id="aw-admin" class="font-heading text-2xl">{{ live ? 'The vote so far' : 'Full vote' }}</h2>
      <p class="text-sm text-muted">Only Admins see this. Percentages are the share of people voting in that award.<template v-if="live"> Updates by itself.</template></p>
    </div>
    <p v-if="failed" role="alert" class="text-sm text-loss">{{ data ? "The latest votes didn't load. These may be out of date." : "The votes didn't load. Refresh the page." }}</p>
    <UiLoader v-if="!data && !failed" size="panel" />
    <div v-if="data" class="grid grid-cols-1 items-start gap-3 sm:grid-cols-2 lg:grid-cols-3">
      <div v-for="a in awards" :key="a.key" class="chamfer relative min-w-0 border border-line bg-surface p-4">
        <h3 class="font-heading text-xl">{{ a.title }}</h3>
        <p class="text-xs text-muted"><span class="tnum">{{ a.voted }}</span> {{ a.voted === 1 ? 'person' : 'people' }} voted</p>
        <ol v-if="a.voted" class="mt-3 flex flex-col gap-2 text-sm">
          <li v-for="r in a.rows.filter((x) => x.votes)" :key="r.nominee.id">
            <span class="flex items-baseline justify-between gap-3">
              <span class="min-w-0 truncate" :class="r.leading ? 'font-semibold' : 'text-muted'">{{ shortGamertag(r.nominee.name) }}<span v-if="r.leading" class="sr-only"> (leading)</span></span>
              <span class="shrink-0 text-xs text-muted">{{ voteText(r.votes) }} <span class="tnum ml-1 text-sm" :class="r.leading ? 'font-bold text-text' : ''">{{ r.percent }}%</span></span>
            </span>
            <span class="mt-1 block h-1 bg-track" aria-hidden="true">
              <span class="block h-full" :class="r.leading ? 'bg-brand' : 'bg-line-strong'" :style="{ width: `${r.percent}%` }" />
            </span>
          </li>
        </ol>
      </div>
    </div>
  </section>
</template>
