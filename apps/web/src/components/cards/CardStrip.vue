<script setup lang="ts">
import { computed } from 'vue'
import CallingCard from './CallingCard.vue'
import { resolveCallingCard } from '@/composables/useCallingCards'

/**
 * The strip across the top of a player card: their calling card, whole and still. Without one, a
 * blurred copy of their picture, so every card has some color of its own.
 */
const props = defineProps<{ card?: string | null; avatarUrl?: string | null }>()
const def = computed(() => resolveCallingCard(props.card))
</script>

<template>
  <div class="relative aspect-[15/4] w-full overflow-hidden bg-surface-2" :class="def ? '' : 'texture-crack'" aria-hidden="true">
    <CallingCard v-if="def" :card="def.id" :image="def.image" backdrop still />
    <img v-else-if="avatarUrl" :src="avatarUrl" alt="" loading="lazy" decoding="async" class="absolute inset-0 size-full scale-150 object-cover opacity-45 blur-xl" />
  </div>
</template>
