<script setup lang="ts">
import PageHeader from '@/components/layout/PageHeader.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import { useReady } from '@/composables/useReady'
import StandingsPanel from '@/components/season/StandingsPanel.vue'
import { site } from '@/config/site'
import { useActiveSeason } from '@/composables/useActiveSeason'

const { season, loading } = useActiveSeason()
// Latched: later reloads (after an action, realtime) keep the content instead of re-showing the loader.
const ready = useReady(() => loading.value)
</script>

<template>
  <div>
    <PageHeader art="ladder" compact :eyebrow="season?.name ?? 'Season'" title="Standings" :description="season ? site.playoffsTbd ? 'Playoffs: TBD.' : `The top ${season.playoff_teams} make the playoffs.` : undefined" :pending="!ready">
      <template #actions>
        <UiButton to="/season" variant="secondary" size="sm">Season hub</UiButton>
        <UiButton to="/playoffs" variant="secondary" size="sm">Playoff bracket</UiButton>
      </template>
    </PageHeader>
    <div class="mx-auto max-w-7xl px-4 py-5 sm:px-6">
      <UiLoader v-if="!ready" />
      <UiEmptyState v-else-if="!season" title="No season running" description="Standings appear once the season starts." />
      <StandingsPanel v-else :season-id="season.id" :season-name="season.name" :playoff-teams="season.playoff_teams" />
    </div>
  </div>
</template>
