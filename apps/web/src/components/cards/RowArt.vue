<script setup lang="ts">
import { computed } from 'vue'
import CallingCard from './CallingCard.vue'
import { resolveCallingCard } from '@/composables/useCallingCards'

/**
 * A player's color behind a table row: their calling card fading out at both ends, so the name on
 * the left stays readable. Without a card, a blurred copy of their picture.
 * Needs a `relative isolate overflow-hidden` parent.
 */
const props = defineProps<{ card?: string | null; avatarUrl?: string | null }>()
const def = computed(() => resolveCallingCard(props.card))
</script>

<template>
  <span class="pointer-events-none absolute inset-0 -z-10 overflow-hidden" :class="def ? 'art-card' : 'art-glow'" aria-hidden="true">
    <CallingCard v-if="def" :card="def.id" :image="def.image" backdrop still class="opacity-75" />
    <img v-else-if="avatarUrl" :src="avatarUrl" alt="" loading="lazy" decoding="async" class="absolute inset-0 size-full scale-150 object-cover opacity-35 blur-2xl saturate-150" />
  </span>
</template>

<style scoped>
.art-card {
  mask-image: linear-gradient(to right, transparent 12%, #000 72%, transparent);
}
.art-glow {
  mask-image: linear-gradient(to right, transparent, #000 15%, transparent 75%);
}
</style>
