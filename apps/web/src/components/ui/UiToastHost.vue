<script setup lang="ts">
import { ref, watch } from 'vue'
import UnlockToast from '@/components/achievements/UnlockToast.vue'
import { useToast } from '@/composables/useToast'
import { pageLoad } from '@/lib/pageLoad'

const { toasts, dismiss } = useToast()
// Unlocks never sit on top of the loading screen; other toasts may (they answer something you just did).
// They come back once its fade-out (220ms, AppSplash) is over.
const behind = ref(pageLoad.covered.value)
watch(pageLoad.covered, (on) => {
  if (on) behind.value = true
  else setTimeout(() => (behind.value = pageLoad.covered.value), 250)
})

const accents = {
  info: 'border-l-text',
  success: 'border-l-win',
  error: 'border-l-loss',
}
</script>

<template>
  <div
    class="pointer-events-none fixed inset-x-4 bottom-[calc(var(--spacing-tabbar)+1.5rem+env(safe-area-inset-bottom))] z-50 print:hidden flex flex-col items-end gap-2 sm:inset-x-auto sm:right-6 lg:bottom-6"
  >
    <!-- Polite region for info/success; errors are announced assertively. -->
    <div aria-live="polite" class="contents">
      <template v-for="t in toasts" :key="t.id">
        <div
          v-if="t.kind !== 'error'"
          v-show="!(t.unlock && behind)"
          class="pointer-events-auto flex w-full max-w-sm animate-toast-in items-start gap-3 border border-l-2 border-line-strong bg-surface-2 px-4 py-3 text-sm shadow-pop"
          :class="t.unlock ? 'border-l-accent' : accents[t.kind]"
        >
          <UnlockToast v-if="t.unlock" :notice="t.unlock" @open="dismiss(t.id)" />
          <p v-else class="flex-1">{{ t.message }}</p>
          <button
            type="button"
            class="text-muted hover:text-text"
            aria-label="Dismiss notification"
            @click="dismiss(t.id)"
          >
            <svg viewBox="0 0 20 20" class="size-4" aria-hidden="true">
              <path d="M5 5l10 10M15 5L5 15" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" />
            </svg>
          </button>
        </div>
      </template>
    </div>
    <div role="alert" class="contents">
      <template v-for="t in toasts" :key="t.id">
        <div
          v-if="t.kind === 'error'"
          class="pointer-events-auto flex w-full max-w-sm animate-toast-in items-start gap-3 border border-l-2 border-line-strong bg-surface-2 px-4 py-3 text-sm shadow-pop"
          :class="accents.error"
        >
          <p class="flex-1">{{ t.message }}</p>
          <button
            type="button"
            class="text-muted hover:text-text"
            aria-label="Dismiss notification"
            @click="dismiss(t.id)"
          >
            <svg viewBox="0 0 20 20" class="size-4" aria-hidden="true">
              <path d="M5 5l10 10M15 5L5 15" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" />
            </svg>
          </button>
        </div>
      </template>
    </div>
  </div>
</template>
