<script setup lang="ts">
import { computed, watch } from 'vue'
import { useRoute } from 'vue-router'
import PageHeader from '@/components/layout/PageHeader.vue'
import GuideCard from '@/components/guides/GuideCard.vue'
import GuideSteps from '@/components/guides/GuideSteps.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiEmptyState from '@/components/ui/UiEmptyState.vue'
import { site } from '@/config/site'
import { findGuide, guidePoster, guideVideo, nextGuide } from '@/content/guides'

/** One guide: the video with its steps written out beside it. */
const route = useRoute()
const guide = computed(() => findGuide(String(route.params.slug)))
const next = computed(() => (guide.value ? nextGuide(guide.value.slug) : null))
watch(guide, (g) => g && (document.title = `${g.title} · ${site.shortName}`), { immediate: true })
</script>

<template>
  <div v-if="guide">
    <PageHeader art="brief" :eyebrow="`Guide · ${guide.audience}`" :title="guide.title" :description="guide.summary" compact>
      <template #actions><UiButton to="/guides" variant="secondary" size="sm">All guides</UiButton></template>
    </PageHeader>
    <div class="mx-auto grid max-w-7xl grid-cols-1 gap-6 px-4 py-6 sm:px-6 lg:grid-cols-[minmax(0,1fr)_22rem]">
      <div class="min-w-0">
        <GuideSteps v-if="guide.written" :steps="guide.steps" />
        <video
          v-else
          class="aspect-video w-full border border-line bg-bg"
          :src="guideVideo(guide)"
          :poster="guidePoster(guide)"
          width="1920"
          height="1080"
          controls
          muted
          playsinline
          preload="none"
          :aria-label="`Video: ${guide.title}. No sound; the steps are written out on this page.`"
        />
        <p v-if="!guide.written" class="mt-2 text-xs text-faint">No sound. The teams and players in the video are made up.</p>
        <div class="mt-4 flex flex-wrap items-center gap-x-4 gap-y-3">
          <UiButton :to="guide.action.to">{{ guide.action.label }}</UiButton>
          <p class="text-sm text-muted">
            In the rulebook:
            <template v-for="(r, i) in guide.rules" :key="r"><template v-if="i">, </template><RouterLink :to="`/rules#${r}`" class="link">{{ r.includes('.') ? 'rule' : 'section' }} {{ r }}</RouterLink></template>
          </p>
        </div>
      </div>
      <aside class="flex flex-col gap-6">
        <GuideSteps v-if="!guide.written" :steps="guide.steps" />
        <section v-if="next" aria-labelledby="next-title">
          <h2 id="next-title" class="eyebrow-line text-muted">Next guide</h2>
          <GuideCard :guide="next" class="mt-3 h-auto!" />
        </section>
      </aside>
    </div>
  </div>
  <div v-else class="mx-auto max-w-7xl px-4 py-10 sm:px-6">
    <UiEmptyState title="Guide not found" description="This guide doesn't exist or has moved.">
      <UiButton to="/guides">All guides</UiButton>
    </UiEmptyState>
  </div>
</template>
