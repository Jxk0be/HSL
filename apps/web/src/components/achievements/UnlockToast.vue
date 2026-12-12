<script setup lang="ts">
import AchievementMedal from './AchievementMedal.vue'
import LevelBadge from './LevelBadge.vue'
import type { UnlockNotice } from '@/lib/unlockNews'

/** The inside of an unlock toast: the medal (or level plate) and what it was. The whole thing is a link. */
defineProps<{ notice: UnlockNotice }>()
defineEmits<{ open: [] }>()
</script>

<template>
  <RouterLink :to="notice.to" class="group flex min-w-0 flex-1 items-center gap-3" @click="$emit('open')">
    <AchievementMedal v-if="notice.medal" v-bind="notice.medal" :size="56" />
    <span v-else-if="notice.level" aria-hidden="true"><LevelBadge :level="notice.level" /></span>
    <span class="flex min-w-0 flex-col gap-0.5">
      <span class="eyebrow text-muted">{{ notice.eyebrow }}<span class="sr-only">: </span></span>
      <span class="font-heading text-lg leading-tight break-words group-hover:underline">{{ notice.title }}</span>
      <span v-if="notice.detail" class="text-muted">{{ notice.detail }}</span>
    </span>
  </RouterLink>
</template>
