<script setup lang="ts">
import { computed } from 'vue'
import UiButton from '@/components/ui/UiButton.vue'
import { applicationState, type MyApplication } from '@/lib/teamApplication'

/** My Team: where the team's application stands, for its captain and manager. */
const props = defineProps<{ application: MyApplication }>()
const state = computed(() => applicationState(props.application))
</script>

<template>
  <section
    class="chamfer relative flex flex-wrap items-center justify-between gap-4 border border-line bg-surface p-5"
    :class="state.todo ? 'card-accent' : ''"
    aria-labelledby="team-application-title"
  >
    <div class="min-w-0 flex-1 basis-64">
      <p class="eyebrow-line text-muted">Team approval</p>
      <h2 id="team-application-title" class="mt-2 font-heading text-2xl leading-tight">{{ state.title }}</h2>
      <p class="mt-1 text-sm text-muted">{{ state.text }}</p>
    </div>
    <UiButton v-if="state.action" to="/team-application" :variant="state.todo ? 'accent' : 'secondary'">{{ state.action }}</UiButton>
  </section>
</template>
