<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { X } from 'lucide-vue-next'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiModal from '@/components/ui/UiModal.vue'
import type { QueuedPlayer } from '@/composables/useEights'
import type { EightsFace } from '@/lib/eightsFaces'
import { shortGamertag } from '@/lib/players'

/**
 * The 8s queue as a lobby of 8 spots. Names show to signed-in viewers; others see how many are in.
 * Admin and Staff (`players` set) also get a remove button per player and Clear queue; the database
 * checks the role again.
 */
const props = withDefaults(
  defineProps<{
    count: number
    names: readonly string[]
    face: (name: string) => EightsFace | null
    players?: QueuedPlayer[] | null
    /** The player being removed, 'all' while clearing, else null. */
    busy?: string | null
  }>(),
  { players: null, busy: null },
)
const emit = defineEmits<{ remove: [player: QueuedPlayer]; clear: [] }>()

const SPOTS = 8
const filled = computed(() => Math.min(props.count, SPOTS))
const spots = computed(() =>
  Array.from({ length: SPOTS }, (_, i) => {
    const player = props.players?.[i] ?? null
    const name = player?.name ?? (props.players ? null : (props.names[i] ?? null))
    return { player, name, taken: name != null || i < filled.value, avatarUrl: name ? (props.face(name)?.avatarUrl ?? null) : null }
  }),
)
const line = computed(() => {
  const left = SPOTS - filled.value
  if (!filled.value) return 'Nobody is waiting. Be the first in.'
  return left ? `${left} more to start a match.` : 'The lobby is full. A match is starting.'
})

const confirmOpen = ref(false)
const countText = computed(() => (props.players?.length === 1 ? 'the 1 player' : `all ${props.players?.length ?? 0} players`))
// Cleared, or everyone left or started a match while the question was open.
watch(
  () => props.players?.length,
  (n) => {
    if (!n) confirmOpen.value = false
  },
)
</script>

<template>
  <section class="chamfer texture-crack relative border border-line-strong bg-surface p-4 [--chamfer-line:var(--color-line-strong)] sm:p-5" aria-labelledby="lobby-title">
    <div class="flex items-end justify-between gap-4">
      <div class="min-w-0">
        <h2 id="lobby-title" class="font-heading text-2xl sm:text-3xl">Queue</h2>
        <p class="mt-1 text-sm text-muted">{{ line }}</p>
      </div>
      <p class="tnum text-4xl leading-none font-bold sm:text-5xl">
        <span class="sr-only">{{ filled }} of {{ SPOTS }} players in the queue</span>
        <span aria-hidden="true">{{ filled }}<span class="text-faint">/{{ SPOTS }}</span></span>
      </p>
    </div>

    <ol class="mt-4 grid grid-cols-4 gap-2 lg:grid-cols-8">
      <li
        v-for="(s, i) in spots"
        :key="i"
        class="relative flex min-w-0 flex-col items-center gap-2 border px-1.5 py-3 text-center"
        :class="s.taken ? 'border-muted bg-surface-2' : 'border-dashed border-line-strong'"
      >
        <UiAvatar v-if="s.name" :src="s.avatarUrl" :name="s.name" size="md" decorative class="sm:size-14!" />
        <span v-else class="grid size-10 place-items-center font-heading text-xl sm:size-14 sm:text-2xl" :class="s.taken ? 'bg-brand text-on-brand' : 'text-faint'" aria-hidden="true">{{ i + 1 }}</span>
        <span class="w-full truncate text-xs sm:text-sm" :class="s.taken ? 'font-semibold' : 'text-faint'" :title="s.name ?? undefined">{{ s.name ? shortGamertag(s.name) : s.taken ? 'Taken' : 'Open' }}</span>
        <button
          v-if="s.player"
          type="button"
          class="ring-focus absolute top-0 right-0 grid size-9 place-items-center text-muted hover:text-text disabled:opacity-50"
          :aria-label="`Remove ${s.player.name} from the queue`"
          title="Remove from the queue"
          :disabled="!!busy"
          @click="emit('remove', s.player)"
        >
          <X class="size-4" aria-hidden="true" />
        </button>
      </li>
    </ol>

    <div v-if="players?.length" class="mt-4 flex flex-wrap items-center justify-between gap-3">
      <PublicLogNotice />
      <UiButton size="sm" variant="danger" :disabled="!!busy" @click="confirmOpen = true">Clear queue</UiButton>
    </div>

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
  </section>
</template>
