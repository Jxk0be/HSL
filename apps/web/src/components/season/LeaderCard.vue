<script setup lang="ts">
import { computed } from 'vue'
import CardStrip from '@/components/cards/CardStrip.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import { playerLink, type LeaderboardRow } from '@/lib/leaderboard'
import { shortGamertag } from '@/lib/players'

/** The season's leader in one stat, on their calling card, with the runners-up below. */
const props = defineProps<{ title: string; rows: LeaderboardRow[]; value: (r: LeaderboardRow) => string }>()
const top = computed(() => props.rows[0])
const rest = computed(() => props.rows.slice(1))
</script>

<template>
  <article v-if="top" class="chamfer relative flex h-full flex-col overflow-hidden border border-line bg-surface">
    <CardStrip :card="top.calling_card" :avatar-url="top.avatar_url" />
    <div class="flex flex-1 flex-col px-4 pb-3">
      <div class="relative -mt-7 flex items-end justify-between gap-3">
        <UiAvatar :src="top.avatar_url" :name="top.name" size="lg" decorative class="size-14! ring-4 ring-surface" />
        <p class="tnum text-3xl leading-none font-bold">{{ value(top) }}</p>
      </div>
      <div class="mt-3 flex items-baseline justify-between gap-3">
        <p class="min-w-0 truncate font-heading text-xl leading-tight">
          <RouterLink v-if="playerLink(top)" :to="playerLink(top)!" class="link-hover">{{ shortGamertag(top.name) }}</RouterLink>
          <template v-else>{{ shortGamertag(top.name) }}</template>
        </p>
        <h3 class="eyebrow shrink-0 text-muted">{{ title }}</h3>
      </div>
      <p class="text-xs text-muted">{{ top.team_name ?? 'No team' }}</p>
      <!-- Phones: just the leader, to keep the page short. -->
      <ol v-if="rest.length" start="2" class="mt-3 hidden flex-col gap-1.5 border-t border-line pt-3 text-sm sm:flex">
        <li v-for="(r, i) in rest" :key="r.player_key" class="flex items-center gap-2.5">
          <span class="tnum w-3 text-xs text-muted">{{ i + 2 }}</span>
          <UiAvatar :src="r.avatar_url" :name="r.name" size="xs" decorative />
          <RouterLink v-if="playerLink(r)" :to="playerLink(r)!" class="min-w-0 flex-1 truncate link-hover">{{ shortGamertag(r.name) }}</RouterLink>
          <span v-else class="min-w-0 flex-1 truncate">{{ shortGamertag(r.name) }}</span>
          <span class="tnum font-bold text-muted">{{ value(r) }}</span>
        </li>
      </ol>
    </div>
  </article>
</template>
