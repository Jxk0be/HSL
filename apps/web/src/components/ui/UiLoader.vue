<script setup lang="ts">
import { onBeforeUnmount } from 'vue'
import { pageLoad } from '@/lib/pageLoad'
import LoaderCartoon from './LoaderCartoon.vue'

/**
 * Put this where content is still loading.
 *  - page:  the body of a page. While the page is first loading, the full-screen overlay
 *           (AppSplash) covers the whole site and this only holds the space; later loading on the
 *           same page (a tab, a search) plays the cartoon right here.
 *  - panel: a card, tab or modal section; always plays in place.
 */
const props = withDefaults(defineProps<{ size?: 'page' | 'panel'; /** Screen reader text. */ label?: string }>(), {
  size: 'page',
  label: 'Loading…',
})

const { covered } = pageLoad
if (props.size === 'page') onBeforeUnmount(pageLoad.enter(props.label))
</script>

<template>
  <div v-if="size === 'page' && covered" class="min-h-[62dvh]" aria-hidden="true" />
  <LoaderCartoon v-else :size="size" :label="label" />
</template>
