<script setup lang="ts">
import { guideLength, guidePoster, type Guide } from '@/content/guides'

defineProps<{ guide: Guide }>()
</script>

<template>
  <RouterLink
    :to="`/guides/${guide.slug}`"
    class="chamfer group relative flex h-full flex-col border border-line bg-surface hover:border-line-strong hover:[--chamfer-line:var(--color-line-strong)] focus-visible:ring-focus"
  >
    <span class="relative block aspect-video overflow-hidden border-b border-line bg-bg">
      <span v-if="guide.written" class="texture-crack grid size-full place-items-center" aria-hidden="true">
        <span class="text-center"><span class="tnum block text-5xl font-bold text-text">{{ guide.steps.length }}</span><span class="eyebrow text-muted">steps</span></span>
      </span>
      <template v-else>
      <img :src="guidePoster(guide)" alt="" width="960" height="540" loading="lazy" decoding="async" class="size-full object-cover" />
      <span class="absolute inset-0 grid place-items-center bg-black/35" aria-hidden="true">
        <span class="chamfer-sm relative grid size-12 place-items-center bg-brand text-on-brand">
          <svg viewBox="0 0 20 20" class="size-6" fill="currentColor"><path d="M6 4l10 6-10 6z" /></svg>
        </span>
      </span>
      <span class="tnum absolute bottom-2 right-2 bg-black/80 px-1.5 py-0.5 text-xs text-text">
        <span class="sr-only">Video length </span>{{ guideLength(guide) }}
      </span>
      </template>
    </span>
    <span class="flex flex-1 flex-col gap-1 p-4">
      <span class="eyebrow text-faint">{{ guide.audience }}</span>
      <span class="font-heading text-2xl leading-tight">{{ guide.title }}</span>
      <span class="text-sm text-muted">{{ guide.summary }}</span>
    </span>
  </RouterLink>
</template>
