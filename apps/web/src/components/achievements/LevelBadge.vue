<script setup lang="ts">
import UiProgress from '@/components/ui/UiProgress.vue'
import { levelLine, levelRatio, type LevelInfo } from '@/lib/achievements'

/**
 * A level number cut into a chamfered stone plate. With `progress` it's the profile version: the
 * plate, "Level", the XP bar and how much is left.
 */
withDefaults(defineProps<{ level: number; size?: 'sm' | 'lg'; progress?: LevelInfo }>(), { size: 'lg', progress: undefined })
</script>

<template>
  <span class="inline-flex max-w-full min-w-0 items-center gap-3 align-middle" :class="progress ? 'w-full' : ''">
    <span
      class="level-plate chamfer relative inline-grid shrink-0 place-items-center font-heading leading-none text-text"
      :class="size === 'sm' ? 'h-5 min-w-6 px-1 text-sm [--cut:5px]' : 'size-12 text-2xl [--cut:10px]'"
    >
      <span><span class="sr-only">Level </span>{{ level }}</span>
    </span>
    <span v-if="progress" class="flex min-w-0 flex-1 flex-col gap-1">
      <span class="eyebrow text-muted" aria-hidden="true">Level</span>
      <UiProgress :value="levelRatio(progress)" label="Progress to the next level" :text="levelLine(progress)" />
      <span class="tnum text-xs text-muted">{{ levelLine(progress) }}</span>
    </span>
  </span>
</template>

<style scoped>
.level-plate {
  --chamfer-line: rgb(236 231 222 / 0.7);
  border: 1px solid rgb(236 231 222 / 0.55);
  background:
    var(--crack-bone) center / 90px,
    linear-gradient(160deg, #4a463f 0%, #26241f 45%, #121214 100%);
  text-shadow: 0 1px 0 #000;
}
</style>
