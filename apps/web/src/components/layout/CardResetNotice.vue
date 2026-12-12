<script setup lang="ts">
import { watch } from 'vue'
import { X } from 'lucide-vue-next'
import { useRoute } from 'vue-router'
import { useCardReset } from '@/composables/useCardReset'

/** Shown once, until it's dismissed or the player gets to the Calling cards page. */
const route = useRoute()
const { reset, dismiss } = useCardReset()
watch(
  () => route.path === '/calling-cards' && !!reset.value,
  (there) => there && void dismiss(),
  { immediate: true },
)
</script>

<template>
  <div v-if="reset" role="status" class="border-b border-accent-dim/40 bg-accent-soft print:hidden">
    <div class="mx-auto flex max-w-7xl items-center gap-3 px-4 py-1 text-sm sm:px-6">
      <p class="flex flex-1 flex-wrap items-center gap-x-3 gap-y-1 py-1.5">
        <span>
          Calling cards now unlock by level. <strong class="font-semibold">{{ reset.name }}</strong> needs level
          {{ reset.level }}, so we gave you a starter card for now.
        </span>
        <RouterLink to="/calling-cards" class="eyebrow text-accent hover:text-accent-strong">Choose an unlocked card →</RouterLink>
      </p>
      <button type="button" class="grid size-9 shrink-0 cursor-pointer place-items-center text-muted hover:text-text" aria-label="Dismiss" @click="dismiss">
        <X class="size-4" aria-hidden="true" />
      </button>
    </div>
  </div>
</template>
