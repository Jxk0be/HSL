<script setup lang="ts">
import UiLoader from './UiLoader.vue'

/**
 * Shows the loading animation until `ready`, then fades the real content in. Use it with
 * `useReady()` so the page only renders once its data has loaded, and never flashes empty states or
 * the wrong UI. Classes and attributes go on the content wrapper only; the loader centers itself.
 */
defineOptions({ inheritAttrs: false })
withDefaults(
  defineProps<{
    ready: boolean
    /** `panel` for a card or section, `page` for the body of a page or tab. */
    size?: 'page' | 'panel'
    /** Screen reader text while loading. */
    label?: string
  }>(),
  { size: 'page', label: 'Loading…' },
)
</script>

<template>
  <Transition name="reveal" mode="out-in">
    <UiLoader v-if="!ready" key="loader" :size="size" :label="label" />
    <div v-else key="content" v-bind="$attrs">
      <slot />
    </div>
  </Transition>
</template>
