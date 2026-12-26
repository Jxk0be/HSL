<script setup lang="ts">
import type { GuideStep } from '@/content/guides'

defineProps<{ steps: readonly GuideStep[] }>()
</script>

<template>
  <section aria-labelledby="steps-title">
    <h2 id="steps-title" class="eyebrow-line text-muted">Step by step</h2>
    <ol class="chamfer relative mt-3 divide-y divide-line border border-line bg-surface" role="list">
      <li v-for="(step, i) in steps" :key="step.title" class="flex gap-3 p-4">
        <span class="tnum text-sm text-accent" aria-hidden="true">{{ i + 1 }}</span>
        <div class="min-w-0">
          <h3 class="font-semibold">{{ step.title }}</h3>
          <p class="mt-0.5 text-sm text-muted">{{ step.text }}</p>
          <ul v-if="step.links" class="mt-1 flex flex-wrap gap-x-5" role="list" :aria-label="`Links: ${step.title}`">
            <li v-for="l in step.links" :key="l.to">
              <a v-if="l.to.startsWith('http')" :href="l.to" target="_blank" rel="noopener noreferrer" class="inline-block py-2 text-sm">
                <span class="link">{{ l.label }}</span><span class="sr-only"> (opens in a new tab)</span>
              </a>
              <RouterLink v-else :to="l.to" class="inline-block py-2 text-sm"><span class="link">{{ l.label }}</span></RouterLink>
            </li>
          </ul>
        </div>
      </li>
    </ol>
  </section>
</template>
