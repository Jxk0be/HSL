<script setup lang="ts">
import { onBeforeUnmount, onMounted, ref } from 'vue'

/**
 * The text of a recruiting card (free agents, teams recruiting). From 640px up it always takes the
 * same height, so every card on the board is the same size; on phones (one column) short posts stay
 * short. Anything taller fades out behind a "Read more" button, which measures the real text.
 */
const props = defineProps<{
  /** Height of the text area in px while closed. */
  height: number
  /** Whose post, for screen readers: "Read more of Kairo's post". */
  name: string
  /** Shown at the bottom, e.g. "Posted Dec 10". */
  date: string
}>()

const open = ref(false)
const long = ref(false)
const content = ref<HTMLElement | null>(null)
let observer: ResizeObserver | null = null
onMounted(() => {
  observer = new ResizeObserver(() => (long.value = (content.value?.offsetHeight ?? 0) > props.height + 1))
  observer.observe(content.value!)
})
onBeforeUnmount(() => observer?.disconnect())
</script>

<template>
  <div class="mt-4 text-sm" :style="{ '--post-h': `${height}px` }">
    <div
      class="overflow-hidden sm:min-h-(--post-h)"
      :class="[open ? '' : 'max-h-(--post-h)', long && !open ? '[mask-image:linear-gradient(to_bottom,#000_calc(100%-2.5rem),transparent)]' : '']"
    >
      <div ref="content" class="wrap-anywhere">
        <slot />
      </div>
    </div>
    <!-- "Read more" sits over the date, so long posts don't make the card taller. -->
    <div class="flex flex-wrap items-center justify-between gap-2 pt-3 sm:min-h-13">
      <div class="flex flex-col items-start gap-0.5">
        <button
          v-if="long"
          type="button"
          class="link leading-5 focus-visible:outline-2 focus-visible:outline-accent"
          :aria-expanded="open"
          @click="open = !open"
        >
          {{ open ? 'Hide' : 'Read more' }}<span class="sr-only"> {{ open ? '' : 'of ' }}{{ name }}'s post</span>
        </button>
        <span class="text-xs text-muted">{{ date }}</span>
      </div>
      <div class="flex gap-2"><slot name="actions" /></div>
    </div>
  </div>
</template>
