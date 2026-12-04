<script setup lang="ts">
import type { RouteLocationRaw } from 'vue-router'

defineProps<{
  label: string
  value: string | number
  hint?: string
  /** 'red' = gold top hairline (needs the viewer's action); default/neutral = bone hairline. */
  accent?: 'red' | 'neutral'
  to?: RouteLocationRaw
}>()
</script>

<template>
  <component
    :is="to ? 'RouterLink' : 'div'"
    :to="to"
    class="card-accent chamfer relative block border border-line bg-surface p-4 sm:p-5 [--cut:10px]"
    :class="to ? 'ring-focus transition-colors hover:border-line-strong hover:bg-surface-2' : ''"
    :style="
      accent === 'red'
        ? { '--chamfer-line': 'var(--color-accent)' }
        : { '--card-accent': 'rgb(236 231 222 / 0.3)', '--chamfer-line': 'rgb(236 231 222 / 0.3)' }
    "
  >
    <p class="eyebrow text-faint">{{ label }}</p>
    <div class="mt-2 flex items-end justify-between gap-2">
      <p class="tnum text-3xl leading-none font-semibold text-text">{{ value }}</p>
      <slot name="trend" />
    </div>
    <p v-if="hint" class="mt-2 text-sm text-muted">{{ hint }}</p>
  </component>
</template>
