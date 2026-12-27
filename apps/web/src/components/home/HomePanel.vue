<script setup lang="ts">
import { useId } from 'vue'

/** A framed box on the home page: title, an optional link on the right, and whatever goes in it. */
defineProps<{ title: string; link?: { label: string; to: string } }>()
const id = useId()
</script>

<template>
  <section class="flex min-w-0 flex-col border border-line bg-surface p-4 sm:p-6" :aria-labelledby="id">
    <div class="mb-4 flex items-baseline justify-between gap-4 sm:mb-5">
      <h2 :id="id" class="font-heading text-2xl leading-none sm:text-3xl">{{ title }}</h2>
      <RouterLink v-if="link" :to="link.to" class="shrink-0 text-sm link">{{ link.label }}</RouterLink>
    </div>
    <slot />
  </section>
</template>
