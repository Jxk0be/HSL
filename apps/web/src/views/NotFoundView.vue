<script setup lang="ts">
import SceneArt from '@/components/brand/SceneArt.vue'
import UiButton from '@/components/ui/UiButton.vue'
</script>

<template>
  <div class="relative isolate overflow-hidden bg-bg">
    <SceneArt name="nightVision" />
    <div class="mx-auto flex max-w-7xl flex-col items-start justify-center px-4 pt-40 pb-16 sm:px-6 sm:pt-56 lg:min-h-[30rem] lg:pt-16">
      <p class="eyebrow-line text-muted">Error 404</p>
      <h1 class="mt-2 font-heading text-5xl sm:text-7xl">Out of bounds</h1>
      <p class="mt-4 max-w-sm text-muted">That page doesn't exist. It may have moved, or the link is wrong.</p>
      <UiButton to="/" class="mt-8">Back to home</UiButton>
    </div>
  </div>
</template>
