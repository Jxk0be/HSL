<script setup lang="ts">
import UiBadge from '@/components/ui/UiBadge.vue'
import UiButton from '@/components/ui/UiButton.vue'
import type { TeamPayment } from '@/composables/useTeamPayments'

/** Team approvals: whether a team paid its entry fee, when, and Staff's comment. */
defineProps<{ teamName: string; payment?: TeamPayment; canEdit: boolean; disabled?: boolean }>()
defineEmits<{ edit: [] }>()

const day = (iso: string) => new Date(iso).toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' })
</script>

<template>
  <div class="flex flex-wrap items-center justify-between gap-x-4 gap-y-2 text-sm">
    <div class="min-w-0 flex-1 basis-56">
      <p class="flex flex-wrap items-center gap-2 text-muted">
        <UiBadge :variant="payment ? 'win' : 'neutral'">{{ payment ? 'Paid' : 'Not paid' }}</UiBadge>
        <span v-if="payment">{{ day(payment.paidAt) }}<template v-if="payment.markedBy"> · marked by {{ payment.markedBy }}</template></span>
      </p>
      <p v-if="payment?.note" class="mt-1 break-words whitespace-pre-line">{{ payment.note }}</p>
    </div>
    <UiButton v-if="canEdit" size="sm" :variant="payment ? 'ghost' : 'secondary'" :disabled="disabled" @click="$emit('edit')">
      {{ payment ? 'Edit' : 'Mark as paid' }}<span class="sr-only">: {{ teamName }}</span>
    </UiButton>
  </div>
</template>
