<script setup lang="ts">
import { computed } from 'vue'
import CallingCard from './CallingCard.vue'
import { resolveCallingCard } from '@/composables/useCallingCards'

/**
 * Puts a player's equipped calling card behind whatever is in the slot (a hero, a list card, a
 * roster row), with a dark wash so text stays readable. With no card it renders the slot as is.
 * `card` is a profiles.calling_card value: a built-in SVG id or an uploaded card's id (image).
 * The wrapper is `relative isolate overflow-hidden`; size and spacing come from the caller's class.
 */
const props = withDefaults(
  defineProps<{
    card?: string | null
    /** Freeze the art (use in lists). */
    still?: boolean
    /** Load the art right away, even while hidden (menus). */
    eager?: boolean
    /** Show the whole card, never zoomed in (page heroes). */
    whole?: boolean
    /** How dark the wash is: 'strong' for dense rows, 'soft' for big heroes. */
    wash?: 'soft' | 'strong'
    as?: string
  }>(),
  { card: null, still: false, eager: false, whole: false, wash: 'strong', as: 'div' },
)

const def = computed(() => resolveCallingCard(props.card))
</script>

<template>
  <component :is="as" class="relative isolate overflow-hidden">
    <template v-if="def">
      <CallingCard :card="def.id" :image="def.image" backdrop :still="still" :eager="eager" :whole="whole" class="-z-10" />
      <div
        class="pointer-events-none absolute inset-0 -z-10"
        :class="
          wash === 'soft'
            ? 'bg-gradient-to-r from-black/85 via-black/55 to-black/10'
            : 'bg-gradient-to-r from-black/85 via-black/55 to-black/15'
        "
        aria-hidden="true"
      />
    </template>
    <slot />
  </component>
</template>
