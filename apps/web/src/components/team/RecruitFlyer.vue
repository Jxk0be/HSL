<script setup lang="ts">
import { ref } from 'vue'
import { Maximize2 } from 'lucide-vue-next'
import UiModal from '@/components/ui/UiModal.vue'
import TeamBanner from './TeamBanner.vue'

/**
 * A recruiting post's image: the whole flyer in a box of one size, so the cards line up. Pressing it shows
 * the flyer full size.
 */
defineProps<{ src: string; teamName: string }>()
const open = ref(false)
</script>

<template>
  <div>
    <button
      type="button"
      class="group relative block aspect-[4/3] w-full overflow-hidden outline-none"
      :aria-label="`Open ${teamName}'s flyer`"
      @click="open = true"
    >
      <TeamBanner :src="src" lazy class="size-full" />
      <span class="absolute right-2 bottom-2 grid size-8 place-items-center bg-black/75 text-muted group-hover:text-text" aria-hidden="true">
        <Maximize2 class="size-4" />
      </span>
      <!-- The focus ring, on top of the picture. -->
      <span class="absolute inset-0 hidden border-3 border-accent group-focus-visible:block" aria-hidden="true"></span>
    </button>
    <UiModal v-model="open" size="lg" :title="teamName">
      <img v-if="open" :src="src" :alt="`${teamName}'s recruiting flyer`" class="mx-auto max-h-[75dvh] max-w-full object-contain" />
      <template v-if="$slots.actions" #footer><slot name="actions" :close="() => (open = false)" /></template>
    </UiModal>
  </div>
</template>
