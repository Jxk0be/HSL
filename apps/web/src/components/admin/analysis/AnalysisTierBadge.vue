<script setup lang="ts">
import UiBadge from '@/components/ui/UiBadge.vue'
import type { Assessment } from '@/lib/analysis'

/** The suggested skill tier as a small badge (advice for staff, not a ruling). */
defineProps<{ assessment: Assessment | undefined }>()
</script>

<template>
  <UiBadge v-if="assessment" :variant="assessment.tier === 'top' || assessment.tier === 'upper' ? 'accent' : assessment.tier === 'unknown' ? 'outline' : 'neutral'">
    {{ assessment.label }}<template v-if="assessment.sample === 'small'"> · small sample</template>
  </UiBadge>
</template>
