<script setup lang="ts">
defineProps<{
  title: string
  eyebrow?: string
  description?: string
  /** Smaller title for admin and tool pages. */
  compact?: boolean
  /** The description depends on data that is still loading: keep its line empty until then. */
  pending?: boolean
}>()
</script>

<template>
  <div class="texture-crack border-b border-line">
    <div class="mx-auto max-w-7xl px-4 sm:px-6" :class="compact ? 'py-5' : 'py-6 sm:py-8'">
      <p v-if="eyebrow" class="eyebrow-line text-accent">{{ eyebrow }}</p>
      <div class="mt-2 flex flex-col gap-3 md:flex-row md:items-end md:justify-between">
        <h1 :class="compact ? 'font-heading text-3xl leading-none sm:text-4xl' : 'font-heading text-4xl leading-none sm:text-6xl'">{{ title }}</h1>
        <div v-if="$slots.actions" class="flex shrink-0 flex-wrap gap-2">
          <slot name="actions" />
        </div>
      </div>
      <p v-if="pending" class="mt-2" aria-hidden="true">&nbsp;</p>
      <p v-else-if="description" class="mt-2 max-w-4xl text-muted">{{ description }}</p>
    </div>
  </div>
</template>
