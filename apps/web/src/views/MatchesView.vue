<script setup lang="ts">
import PageHeader from '@/components/layout/PageHeader.vue'
import MatchesPanel from '@/components/season/MatchesPanel.vue'
import { useSeasonSchedule } from '@/composables/useMatches'

const { season, matches, loading } = useSeasonSchedule()
</script>

<template>
  <div>
    <PageHeader
      art="faceoff"
      eyebrow="Schedule"
      title="Matches"
      :description="`${season?.name ?? 'This season'}. Times are in your time zone.`"
      :pending="loading"
    />
    <div class="mx-auto max-w-7xl px-4 py-5 sm:px-6">
      <MatchesPanel :matches="matches" :loading="loading" sync-query />
    </div>
  </div>
</template>
