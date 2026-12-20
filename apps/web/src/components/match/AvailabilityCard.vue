<script setup lang="ts">
import { ref } from 'vue'
import UiCard from '@/components/ui/UiCard.vue'
import { useAvailability } from '@/composables/useAvailability'
import { matchTimeActions } from '@/composables/useMatchActions'
import { useToast } from '@/composables/useToast'
import { useAuthStore } from '@/stores/auth'
import AvailabilityGrid from './AvailabilityGrid.vue'

/** The availability poll on the match page, for the two teams and staff while no time is agreed. Same poll as in Discord. */
const props = defineProps<{
  match: { id: string; home: { id: string; tag: string }; away: { id: string; tag: string } }
  mySide: 'home' | 'away' | null
  captainOf: string | null
}>()
const emit = defineEmits<{ changed: [] }>()
const auth = useAuthStore()
const toast = useToast()
const { poll, mine, saving, pick } = useAvailability(
  () => props.match.id,
  () => (auth.profile && props.mySide ? { id: auth.profile.id, side: props.mySide } : null),
  (message) => toast.error(message),
)

const busy = ref(false)
async function propose(at: string) {
  busy.value = true
  const r = await matchTimeActions.propose(props.match.id, new Date(at))
  busy.value = false
  if (!r.ok) {
    toast.error(r.message)
    return
  }
  toast.success('Time proposed. The other team can accept it here or in Discord.')
  emit('changed')
}
</script>

<template>
  <UiCard v-if="poll?.open" id="availability" class="scroll-mt-24" accent="neutral" eyebrow="Optional" title="When can you play?">
    <AvailabilityGrid :poll="poll" :home="match.home" :away="match.away" :mine="mine" :can-propose="!!captainOf" :busy="busy" @pick="pick" @propose="propose" />
    <p class="sr-only" role="status">{{ saving ? 'Saving' : '' }}</p>
  </UiCard>
</template>
