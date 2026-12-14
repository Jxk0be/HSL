<script setup lang="ts">
import { computed, ref } from 'vue'
import PageHeader from '@/components/layout/PageHeader.vue'
import UiTabs from '@/components/ui/UiTabs.vue'
import UiButton from '@/components/ui/UiButton.vue'
import TeamGrid from '@/components/season/TeamGrid.vue'
import UiLoadGate from '@/components/ui/UiLoadGate.vue'
import { useReady } from '@/composables/useReady'
import { useTeamList } from '@/composables/useTeams'
import { useActiveSeason } from '@/composables/useActiveSeason'
import { useRecruitBoard } from '@/composables/useRecruiting'
import { useAuthStore } from '@/stores/auth'

const auth = useAuthStore()
const { season, loading: seasonLoading } = useActiveSeason()
const { teams, loading, error } = useTeamList()
const { posts, loading: postsLoading } = useRecruitBoard()
// Filter counts and the description need the season, teams and posts.
const ready = useReady(() => seasonLoading.value || loading.value || postsLoading.value)

const filter = ref<string>('all')
const recruiting = computed(() => new Set(posts.value.map((p) => p.teamId)))

const tabs = computed(() => [
  { value: 'all', label: 'All', count: teams.value.length },
  { value: 'recruiting', label: 'Recruiting', count: recruiting.value.size },
])
const shown = computed(() =>
  filter.value === 'recruiting' && recruiting.value.size ? teams.value.filter((t) => recruiting.value.has(t.id)) : teams.value,
)
</script>

<template>
  <div>
    <PageHeader compact eyebrow="Rosters" title="Find your squad" :description="`${teams.length} teams in ${season?.name ?? 'this season'}. Pick one to see its roster, matches and stats.`" :pending="!ready">
      <template v-if="auth.team" #actions>
        <UiButton to="/my-team" variant="secondary" size="sm">Manage {{ auth.team.tag }}</UiButton>
      </template>
    </PageHeader>
    <div class="mx-auto max-w-7xl px-4 py-5 sm:px-6">
      <UiLoadGate :ready="ready" label="Loading teams…">
        <!-- The filter only shows while a team is recruiting. -->
        <UiTabs v-if="recruiting.size" v-model="filter" :tabs="tabs" label="Filter teams" variant="pill">
          <TeamGrid :teams="shown" :loading="loading" :error="error" :season-id="season?.id" />
        </UiTabs>
        <TeamGrid v-else :teams="shown" :loading="loading" :error="error" :season-id="season?.id" />
      </UiLoadGate>
    </div>
  </div>
</template>
