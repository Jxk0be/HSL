<script setup lang="ts">
import { computed, ref } from 'vue'
import { useIntervalFn } from '@vueuse/core'
import PlayoffBracket from '@/components/stats/PlayoffBracket.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import { roundOneStart } from '@/lib/bracket'
import { useReady } from '@/composables/useReady'
import { usePlayoffBracket } from '@/composables/usePlayoffs'
import { useDivisionChoice } from '@/composables/useStats'

const props = defineProps<{ seasonId: string; seasonName: string }>()

const seasonId = computed(() => props.seasonId)
// With 2+ divisions each has its own bracket.
const { division, divisionId, tabs, loading: divisionsLoading } = useDivisionChoice(seasonId)
const divisionName = computed(() => tabs.value.find((t) => t.value === divisionId.value)?.label)
const { bracket, matches, loading, reload } = usePlayoffBracket(seasonId, divisionId)
const ready = useReady(() => loading.value || divisionsLoading.value)
const seeds = computed(() => bracket.value?.seeds ?? [])

const now = ref(Date.now())
useIntervalFn(() => (now.value = Date.now()), 30_000)
/** Pick'em closes when round 1 starts; after that the link is for its leaderboard. */
const picksOpen = computed(
  () =>
    now.value < Date.parse(roundOneStart(matches.value, bracket.value?.times.start)) &&
    matches.value.every((m) => ['scheduled', 'checkin_open', 'cancelled'].includes(m.status)),
)
</script>

<template>
  <UiLoadGate :ready="ready" label="Loading the bracket…">
    <UiTabs v-if="tabs.length" v-model="division" :tabs="tabs" label="Division" variant="pill" class="mb-6" />
    <div v-if="seeds.length" class="chamfer relative mb-8 flex flex-wrap items-center justify-between gap-3 border border-line bg-surface px-4 py-3">
      <p class="text-sm">
        <span class="font-semibold">Playoff pick'em.</span>
        <span class="text-muted">{{ picksOpen ? ' Call every match before round 1 starts.' : ' See who called it best.' }}</span>
      </p>
      <UiButton to="/pickem#playoffs" size="sm" :variant="picksOpen ? 'primary' : 'secondary'">{{ picksOpen ? 'Make your picks' : 'Leaderboard' }}</UiButton>
    </div>
    <PlayoffBracket :matches="matches" :seeds="seeds" :times="bracket?.times" :season-name="divisionName ? `${seasonName} ${divisionName}` : seasonName" :division="Boolean(divisionName)" :loading="loading" @changed="reload()" />
  </UiLoadGate>
</template>
