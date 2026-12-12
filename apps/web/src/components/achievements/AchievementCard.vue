<script setup lang="ts">
import { computed } from 'vue'
import { Lock } from 'lucide-vue-next'
import AchievementMedal from './AchievementMedal.vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiProgress from '@/components/ui/UiProgress.vue'
import { progressText, RARITY_LABELS, ratio, type Achievement } from '@/lib/achievements'

/** One achievement with its challenge, reward, and the date unlocked or how far along. The slot is for actions. */
const props = defineProps<{ achievement: Achievement }>()
const locked = computed(() => !props.achievement.unlockedAt)
const progress = computed(() => progressText(props.achievement))
const unlockedOn = (iso: string) => new Date(iso).toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' })
</script>

<template>
  <div class="chamfer relative flex gap-4 border border-line bg-surface p-4">
    <AchievementMedal :rarity="achievement.rarity" :icon="achievement.icon" :image-url="achievement.imageUrl" :locked="locked" :size="80" />
    <div class="flex min-w-0 flex-1 flex-col">
      <h3 class="pr-2 font-heading text-xl leading-tight" :class="locked ? 'text-muted' : 'text-text'">{{ achievement.name }}</h3>
      <p class="mt-0.5 text-sm text-muted">{{ achievement.description }}</p>
      <p class="mt-2 flex flex-wrap items-center gap-x-2.5 gap-y-1 text-xs">
        <UiBadge :variant="achievement.rarity === 'legendary' ? 'accent' : 'outline'">{{ RARITY_LABELS[achievement.rarity] }}</UiBadge>
        <span class="tnum text-text">+{{ achievement.xp.toLocaleString('en-US') }} XP</span>
      </p>
      <div class="mt-auto flex items-end justify-between gap-3 pt-3 text-xs text-muted">
        <p v-if="!locked">Unlocked {{ unlockedOn(achievement.unlockedAt!) }}<template v-if="!achievement.active"> · Retired</template></p>
        <div v-else-if="progress" class="w-full">
          <p class="mb-1 flex items-center justify-between gap-2">
            <span class="inline-flex items-center gap-1"><Lock class="size-3" aria-hidden="true" />Locked</span>
            <span class="tnum text-text">{{ progress }}</span>
          </p>
          <UiProgress :value="ratio(achievement)" :label="`Progress: ${achievement.name}`" :text="progress" />
        </div>
        <p v-else class="inline-flex items-center gap-1"><Lock class="size-3" aria-hidden="true" />Given by Staff</p>
        <slot />
      </div>
    </div>
  </div>
</template>
