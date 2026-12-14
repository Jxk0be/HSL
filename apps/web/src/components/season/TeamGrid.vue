<script setup lang="ts">
import { computed } from 'vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import { useReady } from '@/composables/useReady'
import TeamCard from '@/components/team/TeamCard.vue'
import { useTeamHub } from '@/composables/useTeamHub'
import type { TeamSummary } from '@/composables/useTeams'
import { site } from '@/config/site'
import { useAuthStore } from '@/stores/auth'

const props = defineProps<{ teams: TeamSummary[]; loading: boolean; error?: string | null; seasonId?: string | null }>()
const hub = useTeamHub(() => props.seasonId)
// Cards need their records and recruiting posts too, so wait for all of it.
const ready = useReady(() => props.loading || hub.loading.value)
const auth = useAuthStore()
// Best team first once series have been played; teams without one (and every team before week 1) by name.
const sorted = computed(() => {
  const rank = (t: TeamSummary) => hub.records.value.get(t.id)?.rank ?? Infinity
  return [...props.teams].sort((a, b) => {
    const [x, y] = [rank(a), rank(b)]
    return x === y ? a.name.localeCompare(b.name) : x - y
  })
})
</script>

<template>
  <UiLoader v-if="!ready" label="Loading teams…" />
  <p v-else-if="error" role="alert" class="text-loss">{{ error }}</p>
  <UiEmptyState v-else-if="teams.length === 0" title="No teams yet" description="Teams appear here as captains register them during signups.">
    <UiButton to="/my-team">Create a team</UiButton>
    <UiButton :href="site.discordInviteUrl" variant="secondary">Join the Discord</UiButton>
  </UiEmptyState>
  <ul v-else class="grid grid-cols-2 gap-2 sm:grid-cols-3 sm:gap-3 lg:grid-cols-5">
    <li v-for="t in sorted" :key="t.id">
      <TeamCard
        :team="t"
        :record="hub.records.value.get(t.id) ?? null"
        :mine="auth.team?.id === t.id"
        :recruit-post-id="hub.postByTeam.value.get(t.id) ?? null"
        :can-interest="hub.canInterest.value"
        :interested="hub.interestedIds.value.has(hub.postByTeam.value.get(t.id) ?? '')"
        :busy="hub.busyPost.value === hub.postByTeam.value.get(t.id)"
        @interest="hub.interest"
      />
    </li>
  </ul>
</template>
