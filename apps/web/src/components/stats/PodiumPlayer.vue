<script setup lang="ts">
import PodiumCard from './PodiumCard.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import { playerLink, type LeaderboardRow } from '@/lib/leaderboard'

/** A player's card on the leaderboard podium: their calling card on top, the stat in large type. */
defineProps<{ row: LeaderboardRow; rank: number; label: string; value: string }>()
</script>

<template>
  <PodiumCard :name="row.name" :to="playerLink(row)" :card="row.calling_card" :avatar-url="row.avatar_url" :rank="rank" :label="label" :value="value">
    <p class="mt-1 flex items-center gap-2 text-xs text-muted @xs:text-sm">
      <TeamLogo v-if="row.team_id" :tag="row.team_tag ?? ''" :logo-url="row.team_logo_url" size="sm" decorative class="size-5!" />
      <span class="truncate">{{ row.team_name ?? 'No team' }}</span>
    </p>
    <template #note>{{ row.kills }}–{{ row.deaths }}<br class="hidden @xs:inline" /><span class="@xs:hidden"> · </span>{{ row.maps_played }} {{ row.maps_played === 1 ? 'map' : 'maps' }}</template>
  </PodiumCard>
</template>
