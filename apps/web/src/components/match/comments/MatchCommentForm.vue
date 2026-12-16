<script setup lang="ts">
import { computed, onMounted, ref, useId, useTemplateRef } from 'vue'
import UiButton from '@/components/ui/UiButton.vue'
import type { BlockedTerm } from '@/lib/commentFilter'
import { commentProblem, COMMENT_MAX_LENGTH } from '@/lib/matchComments'
import type { CommentResult } from '@/composables/useMatchComments'

/** The comment box: post, reply or edit. Checks length and language as you type; the server re-checks. */
const props = withDefaults(
  defineProps<{
    terms: BlockedTerm[]
    submitLabel: string
    label: string
    placeholder?: string
    initial?: string
    autofocus?: boolean
    cancellable?: boolean
    /** Shown instead of the box's own buttons being usable (e.g. the 3-comment limit). */
    blockedReason?: string | null
    save: (body: string) => Promise<CommentResult>
  }>(),
  { initial: '', placeholder: '' },
)
const emit = defineEmits<{ done: []; cancel: [] }>()

const id = useId()
const body = ref(props.initial)
const busy = ref(false)
const serverError = ref<string | null>(null)
const box = useTemplateRef<HTMLTextAreaElement>('box')
onMounted(() => {
  if (props.autofocus) box.value?.focus()
})

const length = computed(() => body.value.trim().length)
/** Only problems worth showing while typing (an empty box isn't one yet). */
const problem = computed(() => (body.value.trim() ? commentProblem(body.value, props.terms) : null))
const unchanged = computed(() => props.initial !== '' && body.value.trim() === props.initial.trim())
const disabled = computed(() => !body.value.trim() || Boolean(problem.value) || Boolean(props.blockedReason) || unchanged.value)

async function submit() {
  if (disabled.value || busy.value) return
  busy.value = true
  serverError.value = null
  const r = await props.save(body.value)
  busy.value = false
  if (r.ok) {
    body.value = ''
    emit('done')
  } else {
    serverError.value = r.message
  }
}
function onKey(e: KeyboardEvent) {
  if (e.key === 'Enter' && (e.ctrlKey || e.metaKey)) {
    e.preventDefault()
    void submit()
  } else if (e.key === 'Escape' && props.cancellable) {
    e.preventDefault()
    emit('cancel')
  }
}
</script>

<template>
  <form class="flex flex-col gap-2" @submit.prevent="submit">
    <label :for="id" class="sr-only">{{ label }}</label>
    <textarea
      :id="id"
      ref="box"
      v-model="body"
      rows="3"
      :maxlength="COMMENT_MAX_LENGTH + 200"
      :placeholder="placeholder"
      :aria-invalid="problem ? true : undefined"
      :aria-describedby="`${id}-help`"
      class="min-h-20 w-full resize-y border bg-surface-2 px-3 py-2 text-sm text-text placeholder:text-faint focus-visible:outline-2 focus-visible:outline-accent"
      :class="problem ? 'border-loss' : 'border-line-strong'"
      @keydown="onKey"
    />
    <div :id="`${id}-help`" class="flex flex-wrap items-start justify-between gap-x-3 gap-y-1 text-xs" aria-live="polite">
      <p v-if="problem || serverError || blockedReason" class="text-loss">{{ problem ?? serverError ?? blockedReason }}</p>
      <p v-else class="text-faint">Ctrl + Enter to send.</p>
      <p class="tnum ml-auto" :class="length > COMMENT_MAX_LENGTH ? 'text-loss' : 'text-faint'">{{ length }}/{{ COMMENT_MAX_LENGTH }}</p>
    </div>
    <div class="flex flex-wrap justify-end gap-2">
      <UiButton v-if="cancellable" size="sm" variant="ghost" @click="emit('cancel')">Cancel</UiButton>
      <UiButton type="submit" size="sm" :loading="busy" :disabled="disabled">{{ submitLabel }}</UiButton>
    </div>
  </form>
</template>
