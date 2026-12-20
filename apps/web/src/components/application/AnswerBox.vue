<script setup lang="ts">
import { computed, onBeforeUnmount, ref, useId } from 'vue'
import { ANSWER_MAX, ANSWER_MIN, answerLength, BURST_CHARS } from '@/lib/teamApplication'

/**
 * One written answer. Paste and drag-and-drop are off, and text that appears all at once is counted
 * (`blocked`, `burst`, `time`): hints for Staff, nothing is refused because of them.
 */
const props = defineProps<{ label: string; number: number; showProblem?: boolean }>()
const emit = defineEmits<{ blocked: []; burst: [chars: number]; time: [seconds: number] }>()
const model = defineModel<string>({ default: '' })
const id = useId()

const length = computed(() => answerLength(model.value))
const short = computed(() => length.value < ANSWER_MIN)
const invalid = computed(() => Boolean(props.showProblem) && short.value)

const refused = ref(false)
let timer: ReturnType<typeof setTimeout> | undefined
function block() {
  refused.value = true
  clearTimeout(timer)
  timer = setTimeout(() => (refused.value = false), 5000)
  emit('blocked')
}
// Menus and phone keyboards can paste without a paste event.
function beforeInput(e: Event) {
  const type = (e as InputEvent).inputType
  if (type === 'insertFromPaste' || type === 'insertFromDrop' || type === 'insertFromPasteAsQuotation') {
    e.preventDefault()
    block()
  }
}
function onInput(e: Event) {
  const next = (e.target as HTMLTextAreaElement).value
  const added = next.length - model.value.length
  const type = (e as InputEvent).inputType ?? ''
  if (added >= BURST_CHARS && !type.startsWith('history')) emit('burst', added)
  model.value = next
}

// Time counts while someone is typing: a box left open over lunch isn't an hour of writing.
const IDLE_MS = 30_000
let since: number | null = null
let idle: ReturnType<typeof setTimeout> | undefined
function stopClock() {
  clearTimeout(idle)
  if (since !== null) emit('time', Math.round((Date.now() - since) / 1000))
  since = null
}
function active() {
  since ??= Date.now()
  clearTimeout(idle)
  idle = setTimeout(stopClock, IDLE_MS)
}
onBeforeUnmount(() => {
  clearTimeout(timer)
  stopClock()
})
</script>

<template>
  <div>
    <label :for="id" class="flex gap-3 text-sm font-semibold text-text">
      <span class="tnum text-accent" aria-hidden="true">{{ number }}</span>
      <span>{{ label }}</span>
    </label>
    <textarea
      :id="id"
      :value="model"
      rows="5"
      :maxlength="ANSWER_MAX"
      spellcheck="true"
      autocomplete="off"
      data-gramm="false"
      data-gramm_editor="false"
      data-enable-grammarly="false"
      :aria-invalid="invalid ? true : undefined"
      :aria-describedby="`${id}-help`"
      class="mt-3 min-h-32 w-full resize-y border bg-surface-2 px-3 py-2 text-sm leading-6 text-text transition-colors hover:border-muted focus:border-accent focus:outline-none focus-visible:outline-2 focus-visible:outline-offset-1"
      :class="invalid ? 'border-loss' : 'border-line-strong'"
      @input="onInput"
      @beforeinput="beforeInput"
      @keydown="active"
      @blur="stopClock"
      @paste.prevent="block"
      @drop.prevent="block"
      @dragover.prevent
    />
    <p :id="`${id}-help`" class="mt-1 flex flex-wrap justify-between gap-x-4 text-xs">
      <span :class="refused || invalid ? 'text-loss' : 'text-muted'" :role="refused ? 'status' : undefined">
        {{ refused ? 'Pasting is off here. Type it in your own words.' : short ? `At least ${ANSWER_MIN} characters` : 'Long enough' }}
      </span>
      <span class="tnum" :class="invalid ? 'text-loss' : 'text-muted'">{{ length }} / {{ ANSWER_MAX }}</span>
    </p>
  </div>
</template>
