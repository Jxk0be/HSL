<script setup lang="ts">
import { computed } from 'vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import { useReady } from '@/composables/useReady'
import UiButton from '@/components/ui/UiButton.vue'
import BracketPanel from '@/components/season/BracketPanel.vue'
import { site } from '@/config/site'
import { usePlayoffSeason } from '@/composables/usePlayoffs'
import { useDivisions } from '@/composables/useStats'

const { season, loading } = usePlayoffSeason()
// Latched: later reloads (after an action, realtime) keep the content instead of re-showing the loader.
const ready = useReady(() => loading.value)
const size = computed(() => season.value?.playoffTeams ?? 8)
const { multi } = useDivisions(() => season.value?.id)
const description = computed(() =>
  site.playoffsTbd && season.value?.status !== 'complete'
    ? 'TBD. The format, dates and who qualifies will be announced.'
    : `Top ${size.value} ${multi.value ? 'of each division' : 'by regular-season standings'}, single elimination in one night: lose once and you're out. The bracket fills in as each match is scored.`,
)
</script>

<template>
  <div>
    <PageHeader
      art="final"
      eyebrow="Postseason"
      title="Playoffs"
      :description="description"
      :pending="!ready"
    >
      <template #actions>
        <UiButton to="/standings" variant="secondary">Standings</UiButton>
      </template>
    </PageHeader>

    <div class="mx-auto max-w-7xl px-4 py-6 sm:px-6">
      <UiLoader v-if="!ready" />
      <UiEmptyState v-else-if="!season" title="No season yet" description="The bracket shows up once a season reaches the playoffs." />
      <BracketPanel v-else :season-id="season.id" :season-name="season.name" />
    </div>
  </div>
</template>
