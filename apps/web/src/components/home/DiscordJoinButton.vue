<script setup lang="ts">
import { ref } from 'vue'
import { useEventListener } from '@vueuse/core'
import DiscordGlyph from '@/components/brand/DiscordGlyph.vue'
import { useToast } from '@/composables/useToast'
import { useAuthStore } from '@/stores/auth'

/** Starts the Discord sign-in right here, without the login page in between. New players land on setup. */
const auth = useAuthStore()
const toast = useToast()
const busy = ref(false)

async function join() {
  busy.value = true
  try {
    await auth.signInWithDiscord('/dashboard')
  } catch {
    toast.error('Could not start Discord login. Please try again.')
    busy.value = false
  }
}
// The browser's Back button can bring the page back as it was left.
useEventListener(window, 'pageshow', () => (busy.value = false))
</script>

<template>
  <button
    type="button"
    class="chamfer ring-focus relative inline-flex h-14 items-center justify-center gap-3 bg-discord px-7 font-heading text-xl tracking-[0.04em] whitespace-nowrap text-white transition-[filter] [--chamfer-line:var(--color-discord)] hover:brightness-110 disabled:opacity-60 sm:h-16 sm:px-9 sm:text-2xl"
    :disabled="busy"
    :aria-busy="busy || undefined"
    @click="join"
  >
    <DiscordGlyph class="size-6 sm:size-7" />
    {{ busy ? 'Opening Discord…' : 'Join with Discord' }}
  </button>
</template>
