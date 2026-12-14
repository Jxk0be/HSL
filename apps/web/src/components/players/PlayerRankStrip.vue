<script setup lang="ts">
import { computed } from 'vue'
import EightsTierMark from '@/components/eights/EightsTierMark.vue'
import { eloLine, tierForCard, type EightsCard } from '@/lib/eightsTiers'

/**
 * The strip along the bottom of the player header: stat blocks side by side (equal widths on
 * phones). It carries its own dark wash, because the calling card behind it is brightest on the
 * right. `card` null = no confirmed 8s game. The default slot comes first, on the left of the 8s
 * rank (the player's level). `hideRank` is for when the rank couldn't be loaded.
 */
const props = defineProps<{ card: EightsCard | null; hideRank?: boolean }>()
const tier = computed(() => tierForCard(props.card))
</script>

<template>
  <div class="border-t border-line-strong/60 bg-bg/80">
    <div class="mx-auto flex max-w-7xl items-center gap-4 px-4 py-3 *:min-w-0 *:flex-1 sm:gap-10 sm:px-6 sm:*:flex-none">
      <slot />
      <div v-if="!hideRank" class="flex-none!">
        <RouterLink to="/8s" class="group inline-flex max-w-full focus-visible:outline-2 focus-visible:outline-offset-4 focus-visible:outline-accent">
          <EightsTierMark :tier="tier" :size="44" stacked="8s rank">
            <span v-if="card" class="tnum">{{ eloLine(card) }}</span>
            <span v-else class="underline decoration-line-strong underline-offset-4 group-hover:decoration-text">Play 8s to get a rank</span>
          </EightsTierMark>
        </RouterLink>
      </div>
    </div>
  </div>
</template>
