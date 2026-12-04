<script setup lang="ts">
import { computed } from 'vue'
import PlayoffBracket from '@/components/stats/PlayoffBracket.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import { useReady } from '@/composables/useReady'
import { usePlayoffBracket } from '@/composables/usePlayoffs'

const props = defineProps<{ seasonId: string; seasonName: string }>()

const { bracket, matches, loading } = usePlayoffBracket(computed(() => props.seasonId))
const ready = useReady(() => loading.value)
const seeds = computed(() => bracket.value?.seeds ?? [])
</script>

<template>
  <UiLoadGate :ready="ready" variant="cards" :count="4" label="Loading the bracket…">
    <PlayoffBracket :matches="matches" :seeds="seeds" :season-name="seasonName" :loading="loading" />
  </UiLoadGate>
</template>
