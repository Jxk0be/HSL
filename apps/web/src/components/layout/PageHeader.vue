<script setup lang="ts">
import SceneArt from '@/components/brand/SceneArt.vue'
import type { SceneName } from '@/components/brand/scenes'

defineProps<{
  title: string
  eyebrow?: string
  description?: string
  /** Smaller title for admin and tool pages; with `art`, a lower header for pages people open for a table. */
  compact?: boolean
  /** The description depends on data that is still loading: keep its line empty until then. */
  pending?: boolean
  /** Soldiers on the right. The words keep to the left and the buttons go under them. */
  art?: SceneName
}>()
</script>

<template>
  <div class="border-b border-line" :class="art ? 'relative isolate overflow-hidden bg-bg' : 'texture-crack'">
    <SceneArt v-if="art" :name="art" :compact />
    <div class="mx-auto max-w-7xl px-4 sm:px-6" :class="art ? ['flex flex-col justify-center', compact ? 'pt-26 pb-5 sm:pt-32 lg:min-h-40 lg:pt-5 xl:min-h-44' : 'pt-36 pb-6 sm:pt-48 sm:pb-8 lg:min-h-56 lg:pt-8 xl:min-h-64'] : compact ? 'py-5' : 'py-6 sm:py-8'">
      <p v-if="eyebrow" class="eyebrow-line text-accent">{{ eyebrow }}</p>
      <div class="mt-2 flex flex-col gap-3" :class="art ? '' : 'md:flex-row md:items-end md:justify-between'">
        <h1 class="font-heading leading-none" :class="[compact ? (art ? 'text-4xl sm:text-5xl' : 'text-3xl sm:text-4xl') : 'text-4xl sm:text-6xl', art ? 'max-w-xl text-balance break-words' : '', art && !compact ? 'lg:text-5xl xl:text-6xl' : '']">{{ title }}</h1>
        <div v-if="$slots.actions && !art" class="flex shrink-0 flex-wrap gap-2">
          <slot name="actions" />
        </div>
      </div>
      <p v-if="pending" class="mt-2" aria-hidden="true">&nbsp;</p>
      <p v-else-if="description" class="mt-2 text-muted" :class="art ? 'max-w-md text-pretty lg:max-w-sm xl:max-w-md' : 'max-w-4xl'">{{ description }}</p>
      <div v-if="$slots.actions && art" class="mt-4 flex flex-wrap gap-2 empty:hidden"><slot name="actions" /></div>
    </div>
  </div>
</template>
