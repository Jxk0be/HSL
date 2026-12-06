<script setup lang="ts">
import { computed, ref, useId, watch } from 'vue'
import { watchDebounced } from '@vueuse/core'
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiModal from '@/components/ui/UiModal.vue'
import { searchClaimable, type useMyImportedClaims } from '@/composables/useImportedClaims'
import { groupByTeam, rosterLabel, type ClaimablePlayer } from '@/lib/importedClaims'

/**
 * "Already on one of the official teams for Season 1?" Asks first when `ask` is set (onboarding),
 * then lets the player pick their imported row and send a claim for League Staff to review.
 */
const props = defineProps<{ state: ReturnType<typeof useMyImportedClaims>; ask?: boolean }>()
const emit = defineEmits<{ submitted: []; declined: [] }>()
const open = defineModel<boolean>({ default: false })
const id = useId()

const step = ref<'ask' | 'pick'>('pick')
const query = ref('')
const rows = ref<ClaimablePlayer[]>([])
const searching = ref(false)
const loadError = ref<string | null>(null)
const picked = ref<ClaimablePlayer | null>(null)
const note = ref('')
const busy = ref(false)
const error = ref<string | null>(null)

watch(
  open,
  (v) => {
    if (!v) return
    step.value = props.ask ? 'ask' : 'pick'
    query.value = ''
    picked.value = null
    note.value = ''
    error.value = null
  },
  { immediate: true },
)

watchDebounced(
  [query, open, step],
  async () => {
    if (!open.value || step.value !== 'pick') return
    searching.value = true
    const r = await searchClaimable(query.value)
    searching.value = false
    if (r.ok) {
      rows.value = r.value
      loadError.value = null
    } else loadError.value = r.message
  },
  { debounce: 250, immediate: true },
)

const groups = computed(() => groupByTeam(rows.value))

function decline() {
  emit('declined')
  open.value = false
}

async function submit() {
  if (!picked.value) return
  busy.value = true
  const r = await props.state.claim(picked.value.id, note.value)
  busy.value = false
  if (!r.ok) {
    error.value = r.message
    return
  }
  emit('submitted') // before closing, so a parent listening to the close sees the claim first
  open.value = false
}
</script>

<template>
  <UiModal
    v-model="open"
    :title="step === 'ask' ? 'Already on one of the official teams for Season 1?' : 'Claim your Season 1 player'"
    :description="step === 'ask' ? undefined : 'Pick yourself from the old site’s rosters. League Staff check every claim.'"
    size="md"
  >
    <div v-if="step === 'ask'" class="flex flex-col gap-4">
      <p class="text-sm text-muted">
        Season 1 started on the old site. If you played on one of its teams, claim your old player and League Staff
        will link it to this account: your roster spot and your Season 1 stats move over.
      </p>
      <div class="flex flex-wrap justify-end gap-2">
        <UiButton variant="ghost" @click="decline">No, I’m new</UiButton>
        <UiButton variant="accent" @click="step = 'pick'">Yes, find me</UiButton>
      </div>
    </div>

    <form v-else class="flex flex-col gap-4" @submit.prevent="submit">
      <UiInput v-model="query" label="Find yourself" type="search" placeholder="Your old name, Activision ID or team" />
      <p v-if="loadError" role="alert" class="text-sm text-loss">{{ loadError }}</p>
      <p v-else-if="searching && !rows.length" class="text-sm text-muted">Searching…</p>
      <p v-else-if="!rows.length" class="text-sm text-muted">
        Nobody matches. Try another spelling, or ask League Staff in the Discord if you can’t find yourself.
      </p>
      <fieldset v-else class="flex max-h-[45dvh] flex-col gap-3 overflow-y-auto pr-1" :aria-describedby="`${id}-count`">
        <legend class="sr-only">Season 1 players</legend>
        <p :id="`${id}-count`" class="sr-only" aria-live="polite">{{ rows.length }} players</p>
        <div v-for="g in groups" :key="g.key" class="flex flex-col gap-1">
          <p class="eyebrow-line text-muted">{{ g.label }}</p>
          <label
            v-for="p in g.players"
            :key="p.id"
            class="flex min-h-11 cursor-pointer items-center gap-3 border px-3 py-2 text-sm has-[:focus-visible]:shadow-[inset_0_0_0_2px_var(--color-accent)]"
            :class="picked?.id === p.id ? 'border-text bg-surface-2' : 'border-line'"
          >
            <input v-model="picked" type="radio" :name="`${id}-player`" :value="p" class="accent-[var(--color-text)]" />
            <span class="min-w-0 flex-1">
              <span class="block font-semibold break-all">{{ p.name }}</span>
              <span v-if="p.activisionId" class="block text-xs break-all text-muted">{{ p.activisionId }}</span>
            </span>
            <UiBadge v-if="rosterLabel(p)" variant="outline">{{ rosterLabel(p) }}</UiBadge>
          </label>
        </div>
      </fieldset>

      <div v-if="picked" class="flex flex-col gap-1.5">
        <label :for="`${id}-note`" class="eyebrow text-muted">Note for League Staff (optional)</label>
        <textarea
          :id="`${id}-note`"
          v-model="note"
          rows="2"
          maxlength="300"
          placeholder="Anything that helps them check it's you, like your old gamertag"
          class="w-full border border-line-strong bg-surface-2 px-3 py-2 text-sm text-text placeholder:text-faint focus:border-accent-dim focus:outline-none focus-visible:outline-2 focus-visible:outline-offset-0"
        />
        <p class="tnum text-right text-xs text-muted">{{ note.length }}/300</p>
      </div>
      <p v-if="error" role="alert" class="border border-loss/40 bg-loss-soft px-4 py-3 text-sm text-loss">{{ error }}</p>
      <div class="flex flex-wrap justify-end gap-2">
        <UiButton variant="ghost" @click="ask ? decline() : (open = false)">{{ ask ? 'Skip' : 'Cancel' }}</UiButton>
        <UiButton type="submit" :disabled="!picked" :loading="busy">
          {{ picked ? `Claim ${picked.name}` : 'Pick yourself' }}
        </UiButton>
      </div>
    </form>
  </UiModal>
</template>
