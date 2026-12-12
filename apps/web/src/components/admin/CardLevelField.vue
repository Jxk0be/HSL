<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import UiInput from '@/components/ui/UiInput.vue'
import { useCallingCardAdmin } from '@/composables/useCallingCards'
import { MAX_LEVEL, parseLevel } from '@/lib/callingCardLevels'

/** A calling card's "Level required". Raising an existing card's level says who has it on and that they keep it. */
const props = defineProps<{ /** The card being edited; leave out for a new one. */ cardId?: string; /** Its saved level. */ current?: number }>()
const model = defineModel<string>({ required: true })
const { equippedCount } = useCallingCardAdmin()

const level = computed(() => parseLevel(model.value))
const raised = computed(() => !!props.cardId && level.value !== null && level.value > (props.current ?? 1))

/** undefined while loading, null when the count failed */
const wearing = ref<number | null>()
watch(
  () => [props.cardId, raised.value] as const,
  async ([id, up]) => {
    wearing.value = undefined
    if (!id || !up) return
    const n = await equippedCount(id)
    if (id === props.cardId) wearing.value = n
  },
  { immediate: true },
)
const note = computed(() => {
  if (!raised.value) return ''
  const n = wearing.value
  if (n === undefined) return 'Checking who has it on…'
  if (n === null) return 'Anyone who has it on keeps it until they switch to another card.'
  if (n === 0) return 'Nobody has it on right now.'
  return `${n.toLocaleString('en-US')} ${n === 1 ? 'player has' : 'players have'} it on and will keep it. If they switch to another card, they need level ${level.value} to put it back.`
})
</script>

<template>
  <div class="flex flex-col gap-2">
    <UiInput
      v-model="model"
      label="Level required"
      required
      placeholder="1"
      :hint="`1 to ${MAX_LEVEL}. Everyone starts at level 1.`"
      :error="level === null ? `Use a whole number from 1 to ${MAX_LEVEL}.` : ''"
    />
    <p role="status" class="text-sm" :class="note ? 'border border-line bg-surface-2 px-3 py-2' : 'sr-only'">{{ note }}</p>
  </div>
</template>
