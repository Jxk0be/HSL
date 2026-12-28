<script setup lang="ts">
import { computed, ref, useId, watch } from 'vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiDateTimePicker from '@/components/ui/UiDateTimePicker.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import { AHEAD_MS, FORMATS, NOTE_MAX, NOTICE_MS, postProblem, type Scrim } from '@/lib/scrims'

/** Post a scrim: a time, a format and a short note. */
const props = defineProps<{ mine: readonly Scrim[]; now: number; busy?: boolean; serverError?: string | null }>()
const open = defineModel<boolean>({ required: true })
const emit = defineEmits<{ submit: [when: Date, bestOf: number, note: string] }>()

const id = useId()
const when = ref<Date | null>(null)
const bestOf = ref<number | ''>(5)
const note = ref('')
const tried = ref(false)
watch(open, (o) => {
  if (!o) return
  when.value = null
  bestOf.value = 5
  note.value = ''
  tried.value = false
})

const min = computed(() => new Date(props.now + NOTICE_MS))
const max = computed(() => new Date(props.now + AHEAD_MS))
const problem = computed(() => postProblem(when.value, props.mine, props.now))
const noteError = computed(() => (note.value.trim().length > NOTE_MAX ? `Keep the note under ${NOTE_MAX} characters.` : undefined))
// Nothing red before a time is picked.
const shown = computed(() => (tried.value || when.value ? problem.value : null) ?? props.serverError ?? null)

function submit() {
  tried.value = true
  if (problem.value || noteError.value || !when.value || props.busy) return
  emit('submit', when.value, Number(bestOf.value || 5), note.value.trim())
}
</script>

<template>
  <UiModal v-model="open" title="Post a scrim" description="It shows here and in #scrims on Discord. The first team to accept gets it, and you both get a private channel.">
    <form :id="`${id}-form`" class="flex flex-col gap-5" @submit.prevent="submit">
      <UiDateTimePicker v-model="when" label="Start time" :min="min" :max="max" :describedby="`${id}-problem`" />
      <UiSelect v-model="bestOf" label="Format" :options="FORMATS.map((n) => ({ value: n, label: `Best of ${n}` }))" />
      <UiInput v-model="note" label="Note" placeholder="Hardpoint and S&D only" hint="Optional: maps, modes, anything they should know." :error="noteError" autocomplete="off" />
      <p :id="`${id}-problem`" role="alert" class="text-sm text-loss empty:hidden">{{ shown }}</p>
    </form>
    <template #footer>
      <UiButton variant="ghost" :disabled="busy" @click="open = false">Cancel</UiButton>
      <UiButton type="submit" :form="`${id}-form`" :loading="busy">Post scrim</UiButton>
    </template>
  </UiModal>
</template>
