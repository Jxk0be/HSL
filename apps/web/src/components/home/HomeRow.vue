<script setup lang="ts">
import { nextTick, onMounted, ref, useId, useTemplateRef } from 'vue'
import { useEventListener, useResizeObserver } from '@vueuse/core'
import { ChevronLeft, ChevronRight } from 'lucide-vue-next'

/** A titled row of tiles that slides sideways: swipe it, or use the arrows. Tiles go in as `li`s. */
defineProps<{ title: string; link: { label: string; to: string } }>()
const id = useId()
const list = useTemplateRef<HTMLUListElement>('list')
const before = ref(false)
const after = ref(false)

function measure() {
  const el = list.value
  if (!el) return
  before.value = el.scrollLeft > 4
  after.value = el.scrollLeft + el.clientWidth < el.scrollWidth - 4
}
const slide = (dir: 1 | -1) => list.value?.scrollBy({ left: dir * list.value.clientWidth * 0.8, behavior: 'smooth' })
useEventListener(list, 'scroll', measure, { passive: true })
useResizeObserver(list, measure)
onMounted(() => void nextTick(measure))
</script>

<template>
  <section :aria-labelledby="id">
    <div class="mb-4 flex items-end justify-between gap-4 border-b border-line">
      <h2 :id="id" class="-mb-px border-b-2 border-accent pb-2.5 font-heading text-2xl leading-none sm:text-3xl">{{ title }}</h2>
      <div class="flex items-center gap-2 pb-2">
        <template v-if="before || after">
          <button type="button" class="arrow" :disabled="!before" aria-label="Back" @click="slide(-1)"><ChevronLeft class="size-4" aria-hidden="true" /></button>
          <button type="button" class="arrow" :disabled="!after" aria-label="Forward" @click="slide(1)"><ChevronRight class="size-4" aria-hidden="true" /></button>
        </template>
        <RouterLink :to="link.to" class="ml-2 text-sm link">{{ link.label }}</RouterLink>
      </div>
    </div>
    <ul ref="list" class="row-list flex snap-x snap-proximity gap-3 overflow-x-auto"><slot /></ul>
  </section>
</template>

<style scoped>
.row-list {
  scrollbar-width: none;
}
.row-list > :slotted(li) {
  flex: none;
  width: 10.5rem;
  scroll-snap-align: start;
}
.arrow {
  display: none;
  place-items: center;
  width: 2rem;
  height: 2rem;
  border: 1px solid var(--color-line-strong);
}
.arrow:hover:not(:disabled) {
  background: var(--color-surface-3);
}
.arrow:disabled {
  opacity: 0.35;
}
@media (min-width: 40rem) {
  .row-list > :slotted(li) {
    width: 12.35rem;
  }
  .arrow {
    display: grid;
  }
}
</style>
