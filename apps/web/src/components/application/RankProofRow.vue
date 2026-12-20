<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import UiAvatar from '@/components/ui/UiAvatar.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import { ACCEPTED_IMAGE_TYPES } from '@/lib/image'
import { PROOF_KINDS, proofKind, proofProblem, type ApplicationPlayer, type ProofKind } from '@/lib/teamApplication'
import { RANK_LABELS } from '@/lib/validation/profile'

/** One player on the application: their rank, and a screenshot for players the league has no stats for. */
const props = defineProps<{ player: ApplicationPlayer; image?: string; uploading?: boolean; error?: string | null }>()
const emit = defineEmits<{ upload: [kind: ProofKind, url: string, file: File] }>()

const kind = ref<ProofKind | ''>('current_cod')
const url = ref('')
const replacing = ref(false)
const tried = ref(false)
const input = ref<HTMLInputElement | null>(null)

const needsLink = computed(() => Boolean(kind.value) && proofKind(kind.value).needsLink)
const problem = computed(() => proofProblem(kind.value, needsLink.value ? url.value : ''))
const editing = computed(() => props.player.needs_proof && (!props.player.proof || replacing.value))
watch(
  () => props.player.proof?.path,
  () => (replacing.value = false),
)

function choose() {
  tried.value = true
  if (!problem.value) input.value?.click()
}
function picked(e: Event) {
  const el = e.target as HTMLInputElement
  const file = el.files?.[0]
  el.value = ''
  if (file && kind.value) emit('upload', kind.value, needsLink.value ? url.value : '', file)
}
</script>

<template>
  <li class="px-4 py-4">
    <div class="flex items-center gap-3">
      <UiAvatar :src="player.avatar_url" :name="player.name" size="sm" decorative class="shrink-0" />
      <div class="min-w-0 flex-1 text-sm">
        <p class="truncate font-semibold text-text">{{ player.name }}</p>
        <p class="text-muted">{{ player.rank ? RANK_LABELS[player.rank] : 'No rank on their profile' }}</p>
      </div>
      <p v-if="!player.needs_proof" class="text-right text-xs text-muted">Has league stats</p>
      <template v-else-if="player.proof && !replacing">
        <a v-if="image" :href="image" target="_blank" rel="noopener" class="shrink-0">
          <img :src="image" :alt="`Rank screenshot for ${player.name}`" class="h-12 w-20 border border-line-strong object-cover" />
        </a>
        <div class="flex shrink-0 flex-col items-end gap-1 text-xs text-muted">
          <span>{{ proofKind(player.proof.kind).short }}</span>
          <button type="button" class="link" @click="replacing = true">
            Replace<span class="sr-only"> the screenshot for {{ player.name }}</span>
          </button>
        </div>
      </template>
      <p v-else-if="!player.proof" class="text-right text-xs font-semibold text-accent">Proof needed</p>
    </div>
    <div v-if="editing" class="mt-3 grid grid-cols-1 gap-3 sm:grid-cols-[1fr_auto] sm:items-end">
      <UiSelect v-model="kind" label="What the screenshot shows" :options="PROOF_KINDS" :disabled="uploading" />
      <UiInput
        v-if="needsLink"
        v-model="url"
        type="url"
        class="sm:col-span-2 sm:row-start-2"
        :label="`Link to their ${proofKind(kind).short}`"
        placeholder="https://"
        :error="tried && problem ? problem : undefined"
        :disabled="uploading"
        required
      />
      <div class="flex gap-2">
        <UiButton type="button" variant="secondary" :loading="uploading" @click="choose">
          Choose screenshot<span class="sr-only"> for {{ player.name }}</span>
        </UiButton>
        <UiButton v-if="replacing" type="button" variant="ghost" :disabled="uploading" @click="replacing = false">Cancel</UiButton>
      </div>
      <input
        ref="input"
        type="file"
        class="hidden"
        :accept="ACCEPTED_IMAGE_TYPES.join(',')"
        :aria-label="`Rank screenshot for ${player.name}`"
        @change="picked"
      />
    </div>
    <p v-if="error" role="alert" class="mt-2 text-xs text-loss">{{ error }}</p>
  </li>
</template>
