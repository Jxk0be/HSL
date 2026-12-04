<script setup lang="ts">
import CardBackdrop from '@/components/cards/CardBackdrop.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import { playerLink, type LeaderboardRow } from '@/lib/leaderboard'

defineProps<{
  title: string
  rows: LeaderboardRow[]
  value: (r: LeaderboardRow) => string
}>()
</script>

<template>
  <section class="chamfer relative border border-line bg-surface" :aria-label="title">
    <h3 class="border-b border-line px-4 py-3 font-heading text-lg">{{ title }}</h3>
    <ol v-if="rows.length" class="divide-y divide-line">
      <CardBackdrop v-for="(r, i) in rows" :key="r.player_key" as="li" :card="r.calling_card" still class="flex items-center gap-3 px-4 py-2.5 text-sm">
        <span class="tnum w-5 font-mono" :class="i === 0 ? 'text-text' : 'text-faint'">{{ i + 1 }}</span>
        <UiAvatar :src="r.avatar_url" :name="r.name" size="xs" decorative />
        <RouterLink v-if="playerLink(r)" :to="playerLink(r)!" class="min-w-0 flex-1 truncate link-hover">{{ r.name }}</RouterLink>
        <span v-else class="min-w-0 flex-1 truncate">{{ r.name }}</span>
        <span v-if="r.incomplete" class="text-xs text-muted" :title="r.incomplete_reason ?? undefined">*<span class="sr-only"> incomplete data</span></span>
        <span v-if="r.team_tag" class="text-xs text-muted">{{ r.team_tag }}</span>
        <span class="tnum text-base font-bold" :class="i === 0 ? 'text-text' : 'text-muted'">{{ value(r) }}</span>
      </CardBackdrop>
    </ol>
    <p v-else class="px-4 py-6 text-sm text-muted">No stats yet.</p>
  </section>
</template>
