<script setup lang="ts">
import { Ban } from 'lucide-vue-next'
import LeagueTime from '@/components/match/LeagueTime.vue'
import type { TeamBan } from '@/lib/teamBans'

/**
 * The full-width notice on a banned team's page, a banned player's page and matches they played:
 * who was banned, when and why (the reason is public, as in the audit log).
 */
defineProps<{ ban: TeamBan; kind: 'team' | 'player' | 'match' }>()
</script>

<template>
  <div role="note" class="chamfer relative flex items-start gap-3 border border-loss/50 bg-loss-soft px-4 py-3 [--chamfer-line:rgb(240_138_108/0.5)]">
    <Ban class="mt-0.5 size-5 shrink-0 text-loss" aria-hidden="true" />
    <div class="min-w-0 text-sm">
      <p class="font-bold text-loss">
        <template v-if="kind === 'team'">This team is banned from the league</template>
        <template v-else-if="kind === 'player'">Banned from the league with {{ ban.name }} [{{ ban.tag }}]</template>
        <template v-else>{{ ban.name }} [{{ ban.tag }}] is banned from the league</template>
      </p>
      <p v-if="ban.reason" class="mt-0.5 text-text">{{ ban.reason }}</p>
      <p class="mt-1 text-xs text-muted">
        Banned <LeagueTime :iso="ban.bannedAt" />.
        <template v-if="kind === 'team'">Results stay as played; every match it hadn't played yet was forfeited. Its players are banned for good.</template>
        <template v-else-if="kind === 'match'">Results stay as played. Matches it hadn't played were forfeited.</template>
        <template v-else>Stats stay as played.</template>
      </p>
    </div>
  </div>
</template>
