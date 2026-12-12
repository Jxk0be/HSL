<script setup lang="ts">
import { computed } from 'vue'
import AchievementMedal from './AchievementMedal.vue'
import { RARITY_LABELS, showcase, unlockedCount, type Achievement } from '@/lib/achievements'

/** The player page's row of up to 5 medals: pins first, then the latest unlocked. Each opens the full list at that achievement. */
const props = defineProps<{ achievements: Achievement[]; playerId: string; own?: boolean }>()
const shown = computed(() => showcase(props.achievements))
const all = computed(() => `/players/${props.playerId}/achievements`)
</script>

<template>
  <section aria-labelledby="achievements-title" class="@container min-w-0">
    <div class="mb-3 flex items-center gap-3">
      <h2 id="achievements-title" class="eyebrow-line text-muted">Achievements</h2>
      <p class="tnum text-xs text-muted">{{ unlockedCount(achievements) }} of {{ achievements.length }}</p>
      <RouterLink :to="all" class="link ml-auto text-sm">View all<span class="sr-only"> achievements</span></RouterLink>
    </div>
    <p v-if="!shown.length" class="chamfer relative border border-line bg-surface px-4 py-3 text-sm text-muted">
      No achievements yet.
      <RouterLink v-if="own" :to="all" class="link">See the challenges</RouterLink>
    </p>
    <!-- Always five across, never scrolls: the medals shrink with the row, and a narrow one shows names only. -->
    <ul
      v-else
      aria-label="Achievements on show"
      class="texture-crack chamfer relative grid grid-cols-5 gap-x-1.5 border border-line bg-surface px-2 py-4 @2xl:gap-x-4 @2xl:px-4 @2xl:py-5"
    >
      <li v-for="a in shown" :key="a.id" class="min-w-0">
        <RouterLink :to="{ path: all, hash: `#${a.id}` }" class="group ring-focus flex h-full flex-col items-center text-center">
          <AchievementMedal :rarity="a.rarity" :icon="a.icon" :image-url="a.imageUrl" :size="104" class="aspect-square h-auto! w-full! max-w-26 transition-transform duration-200 group-hover:scale-105 motion-reduce:transition-none" />
          <p class="mt-2 font-heading text-sm leading-tight underline-offset-4 group-hover:underline @2xl:mt-3 @2xl:text-lg">{{ a.name }}</p>
          <p class="sr-only @2xl:not-sr-only @2xl:mt-1 @2xl:text-xs @2xl:text-muted"><span class="sr-only">{{ RARITY_LABELS[a.rarity] }}. </span>{{ a.description }}</p>
        </RouterLink>
      </li>
    </ul>
  </section>
</template>
