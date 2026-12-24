<script setup lang="ts">
import { computed } from 'vue'
import UiBadge from '@/components/ui/UiBadge.vue'
import { site } from '@/config/site'

/** My Team, for whoever runs the team: whether Staff marked the entry fee as paid, and how to pay it. */
const props = defineProps<{ paidAt: string | null; approved: boolean }>()
const day = computed(() =>
  props.paidAt ? new Date(props.paidAt).toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' }) : null,
)
</script>

<template>
  <section class="chamfer relative border border-line bg-surface p-5" :class="paidAt ? '' : 'card-accent'" aria-labelledby="team-payment-title">
    <p class="eyebrow-line text-muted">Entry fee</p>
    <div class="mt-2 flex flex-wrap items-center gap-3">
      <h2 id="team-payment-title" class="font-heading text-2xl leading-tight">{{ site.entryFee }}</h2>
      <UiBadge :variant="paidAt ? 'win' : 'neutral'">{{ paidAt ? 'Paid' : 'Not paid' }}</UiBadge>
    </div>
    <p v-if="paidAt" class="mt-1 text-sm text-muted">
      Staff marked it as paid on {{ day }}.<template v-if="!approved"> If they deny the team, you get it back.</template>
    </p>
    <template v-else>
      <p class="mt-1 text-sm">{{ site.entryPay }}</p>
      <p class="mt-1 text-sm text-muted">
        <template v-if="!approved">Staff can't approve the team until it's paid. If they deny the team, you get it back. </template>Already paid? It shows here once Staff mark it.
      </p>
    </template>
  </section>
</template>
