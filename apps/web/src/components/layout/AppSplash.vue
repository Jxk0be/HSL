<script setup lang="ts">
import { computed } from 'vue'
import LoaderCartoon from '@/components/ui/LoaderCartoon.vue'
import { site } from '@/config/site'
import { pageLoad } from '@/lib/pageLoad'
import { useAuthStore } from '@/stores/auth'

/**
 * The loading screen: covers the whole site (nav included) on the first visit and while a page
 * loads. lib/pageLoad.ts decides when. Toasts stay above it.
 */
const auth = useAuthStore()
const show = computed(() => !auth.ready || pageLoad.covered.value)
const label = computed(() => (auth.ready ? pageLoad.label.value : `Loading ${site.name}…`))
</script>

<template>
  <Transition name="splash">
    <div v-if="show" class="fixed inset-0 z-[45] overflow-hidden bg-bg print:hidden">
      <LoaderCartoon size="screen" :label="label" />
    </div>
  </Transition>
</template>

<style scoped>
.splash-enter-active {
  transition: opacity 90ms ease-out;
}
.splash-leave-active {
  transition: opacity 220ms ease-in;
  pointer-events: none;
}
.splash-enter-from,
.splash-leave-to {
  opacity: 0;
}
</style>
