<script setup lang="ts">
import { ref, watch } from 'vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiModal from '@/components/ui/UiModal.vue'

/**
 * Asks Staff to confirm before someone else's post comes down (free agents and teams recruiting).
 */
const props = defineProps<{
  /** Whose post it is. */
  name: string
  /** Where else it disappears, e.g. "#teams-recruiting". */
  channel: string
  busy?: boolean
}>()
const open = defineModel<boolean>({ required: true })
defineEmits<{ confirm: [] }>()

// Keep the name while the window closes: the page clears it at once.
const shown = ref(props.name)
watch(
  () => props.name,
  (n) => {
    if (n) shown.value = n
  },
)
</script>

<template>
  <UiModal v-model="open" size="sm" title="Take this post down?" :description="`${shown}'s post comes off the site and out of ${channel}. They have to post again to get it back.`">
    <template #footer>
      <UiButton variant="ghost" :disabled="busy" @click="open = false">Keep it</UiButton>
      <UiButton variant="danger" :loading="busy" @click="$emit('confirm')">Take down</UiButton>
    </template>
  </UiModal>
</template>
