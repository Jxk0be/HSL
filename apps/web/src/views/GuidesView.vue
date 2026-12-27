<script setup lang="ts">
import PageHeader from '@/components/layout/PageHeader.vue'
import GuideCard from '@/components/guides/GuideCard.vue'
import { guideGroups } from '@/content/guides'
</script>

<template>
  <div>
    <PageHeader art="brief" eyebrow="Rules" title="Guides" description="How everything works, on the website and in Discord. Every step is written out, and most guides have a short video without sound." />
    <div class="mx-auto flex max-w-7xl flex-col gap-8 px-4 py-6 sm:px-6">
      <section v-for="group in guideGroups" :key="group.label" :aria-label="group.label">
        <h2 class="eyebrow-line text-muted">{{ group.label }}</h2>
        <ul class="mt-3 grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4" role="list">
          <li v-for="guide in group.guides" :key="guide.slug"><GuideCard :guide="guide" /></li>
        </ul>
      </section>
      <p class="text-sm text-muted">
        The <RouterLink to="/rules" class="link">rulebook</RouterLink> always has the last word. Still stuck? Type <span class="font-semibold text-text">/help</span> in Discord.
      </p>
    </div>
  </div>
</template>
