<script setup lang="ts">
import { computed } from 'vue'
import type { Tier } from '@/lib/eightsTiers'

/**
 * A tier as a 7-step bar: one lit step per level, bone, with Iridescent fully lit in gold.
 * Null = placements (no steps lit). The name is text next to it unless `bare`.
 */
const props = defineProps<{ tier: Tier | null; bare?: boolean }>()

const lit = computed(() => props.tier?.level ?? 0)
const top = computed(() => props.tier?.id === 'iridescent')
const label = computed(() => props.tier?.name ?? 'Unranked')
</script>

<template>
  <span class="inline-flex items-center gap-1.5 align-middle" :title="bare ? label : undefined">
    <span class="flex items-end gap-px" aria-hidden="true">
      <span
        v-for="n in 7"
        :key="n"
        class="w-[3px]"
        :style="{ height: `${4 + n}px` }"
        :class="n <= lit ? (top ? 'bg-accent' : 'bg-text') : 'bg-line-strong'"
      />
    </span>
    <span v-if="!bare" class="eyebrow" :class="top ? 'text-accent' : tier ? 'text-muted' : 'text-faint'">{{ label }}</span>
    <span v-else class="sr-only">{{ label }}</span>
  </span>
</template>
