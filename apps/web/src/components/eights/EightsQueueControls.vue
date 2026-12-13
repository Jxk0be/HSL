<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { X } from 'lucide-vue-next'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiModal from '@/components/ui/UiModal.vue'
import type { QueuedPlayer } from '@/composables/useEights'

/** Admin and Staff: take a player out of the 8s queue, or clear it. The database checks the role again. */
const props = defineProps<{
  players: QueuedPlayer[]
  /** The player being removed, 'all' while clearing, else null. */
  busy: string | null
}>()
const emit = defineEmits<{ remove: [player: QueuedPlayer]; clear: [] }>()

const confirmOpen = ref(false)
const countText = computed(() => (props.players.length === 1 ? 'the 1 player' : `all ${props.players.length} players`))
// Cleared, or everyone left or started a match while the question was open.
watch(
  () => props.players.length,
  (n) => {
    if (!n) confirmOpen.value = false
  },
)
</script>

<template>
  <div class="mt-4 flex flex-col gap-3">
    <div class="flex flex-wrap items-center justify-between gap-2">
      <h3 class="text-sm text-muted">In the queue</h3>
      <UiButton size="sm" variant="danger" :disabled="!!busy" @click="confirmOpen = true">Clear queue</UiButton>
    </div>
    <ul class="grid grid-cols-1 gap-2 sm:grid-cols-2 lg:grid-cols-4">
      <li v-for="p in players" :key="p.user_id" class="flex items-center justify-between gap-2 border border-line bg-surface-2 pl-3 text-sm">
        <span class="min-w-0 truncate">{{ p.name }}</span>
        <button
          type="button"
          class="ring-focus flex size-10 shrink-0 items-center justify-center text-muted hover:bg-surface-3 hover:text-text disabled:opacity-50"
          :aria-label="`Remove ${p.name} from the queue`"
          title="Remove from the queue"
          :disabled="!!busy"
          @click="emit('remove', p)"
        >
          <X class="size-4" aria-hidden="true" />
        </button>
      </li>
    </ul>
    <PublicLogNotice />

    <UiModal v-model="confirmOpen" title="Clear the 8s queue?" size="sm">
      <div class="flex flex-col gap-4 text-sm">
        <p>This takes {{ countText }} out of the queue. They can join again right away. Matches that have already started aren't affected.</p>
        <PublicLogNotice />
      </div>
      <template #footer>
        <UiButton variant="ghost" @click="confirmOpen = false">Cancel</UiButton>
        <UiButton variant="danger" :loading="busy === 'all'" :disabled="!!busy" @click="emit('clear')">Clear queue</UiButton>
      </template>
    </UiModal>
  </div>
</template>
