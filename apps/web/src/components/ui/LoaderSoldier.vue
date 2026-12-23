<script setup lang="ts">
import { computed } from 'vue'
import type { SoldierPose } from '@/lib/loaderScene'
import { ARM, SHOULDER } from '@/lib/tankScene'
import LoaderGrenade from './LoaderGrenade.vue'

/**
 * A cartoon operator for the loading cartoons, facing right with his feet at 0,0: big head, helmet
 * and comms headset. `rival` swaps bone and gold for ash.
 */
const props = defineProps<{ pose: SoldierPose; rival?: boolean; alarmed?: boolean }>()

const suit = computed(() => (props.rival ? 'fill-faint' : 'fill-text'))
const gear = computed(() => (props.rival ? 'fill-line-strong' : 'fill-muted'))
const trim = computed(() => (props.rival ? 'fill-muted' : 'fill-accent'))
const helmet = computed(() => {
  const h = props.pose.helmet
  return `translate(${h.x.toFixed(1)} ${h.y.toFixed(1)}) rotate(${h.spin.toFixed(1)} 2 -78)`
})
</script>

<template>
  <g :transform="`translate(0 ${pose.y.toFixed(1)}) rotate(${pose.lean.toFixed(1)})`" class="stroke-bg" stroke-width="2.5" stroke-linejoin="round" stroke-linecap="round">
    <!-- Rifle slung on his back while his arm is free -->
    <g v-if="pose.arm && !rival" transform="translate(-15 -42) rotate(-118)">
      <path d="M-20-5h14v10h-8l-6 4z" class="fill-faint" />
      <path d="M-8-5h28v9h-28z" class="fill-faint" />
      <path d="M20-3h14v6h-14z" class="fill-muted" />
    </g>
    <!-- Legs and boots -->
    <path d="M-14-22h12v18h-12zM3-22h12v18h-12z" :class="suit" />
    <path d="M-16-7h15q3 0 3 7h-18zM2-7h14q4 0 4 7h-18z" :class="gear" />
    <!-- Body and vest -->
    <rect x="-17" y="-50" width="35" height="31" rx="9" :class="suit" />
    <path d="M-13-46h27v21h-27z" :class="gear" />
    <path d="M-9-34h8v9h-8zM2-34h8v9h-8z" :class="suit" />

    <!-- Head: balaclava, eye slit, headset -->
    <circle cx="2" cy="-66" r="20" :class="gear" />
    <path d="M1-74h17q4 6 3 13h-20q-5-7 0-13z" class="fill-brand" />
    <g v-if="pose.out" class="stroke-bg" stroke-width="2.2">
      <path d="M4-71l5 6M9-71l-5 6M13-71l5 6M18-71l-5 6" />
    </g>
    <template v-else>
      <g class="fill-bg" stroke="none">
        <ellipse cx="9" cy="-67.5" rx="2.4" :ry="alarmed ? 1.8 : 3.4" />
        <ellipse cx="17" cy="-67.5" rx="2.2" :ry="alarmed ? 1.8 : 3.4" />
      </g>
      <path v-if="!alarmed" d="M3-74l8 3M21-74l-5 3" stroke-width="2.6" />
    </template>
    <!-- Helmet -->
    <g :transform="helmet">
      <path d="M-20-72q0-21 22-21t23 19l2 3h-27l-4 5h-15q-2-3-1-6z" :class="suit" />
      <path d="M8-92q8 2 12 8l-8 3q-4-5-9-6z" :class="trim" />
    </g>
    <rect x="-12" y="-74" width="11" height="15" rx="4" :class="trim" />
    <path d="M-5-59q4 8 13 7" fill="none" :class="rival ? 'stroke-muted' : 'stroke-accent'" stroke-width="2" />

    <!-- One arm for balance, the other throws (or points, or cheers) -->
    <template v-if="pose.arm">
      <path d="M12-42q3 11 13 8" fill="none" stroke-width="10" />
      <path d="M12-42q3 11 13 8" fill="none" :class="rival ? 'stroke-faint' : 'stroke-text'" stroke-width="6" />
      <circle cx="26" cy="-34" r="5" :class="gear" />
      <g :transform="`translate(${SHOULDER.x} ${SHOULDER.y}) rotate(${pose.arm.angle.toFixed(1)})`">
        <path :d="`M0 0h${ARM - 3}`" stroke-width="11" />
        <path :d="`M0 0h${ARM - 3}`" :class="rival ? 'stroke-faint' : 'stroke-text'" stroke-width="7" />
        <circle :cx="ARM" cy="0" r="5.5" :class="gear" />
        <LoaderGrenade v-if="pose.arm.grenade" :transform="`translate(${ARM + 5} -3) rotate(${-pose.arm.angle}) scale(1.2)`" />
      </g>
    </template>
    <!-- Rifle and arms -->
    <g v-else :transform="`rotate(${pose.gun.toFixed(1)} 4 -40) translate(${(-pose.recoil).toFixed(1)} 0)`">
      <path v-if="pose.mag !== null" :transform="`translate(${(-pose.mag * 0.15).toFixed(1)} ${pose.mag.toFixed(1)})`" d="M24-38h8l3 14h-8z" :class="trim" />
      <path d="M-6-45h14v10h-8l-6 4z" class="fill-faint" />
      <path d="M6-47h30v10h-30z" class="fill-faint" />
      <path d="M36-45h14v6h-14zM50-44h8v4h-8z" class="fill-muted" />
      <path d="M15-53h10v6h-10z" class="fill-faint" />
      <path d="M-6-42q4 12 18 7" fill="none" stroke-width="10" />
      <path d="M-6-42q4 12 18 7" fill="none" :class="rival ? 'stroke-faint' : 'stroke-text'" stroke-width="6" />
      <circle cx="13" cy="-35" r="5" :class="gear" />
      <circle cx="40" cy="-37" r="5" :class="gear" />
      <g v-if="pose.flash" stroke="none">
        <path d="M58-42l8-10 1 7 12-5-6 8 10 0-10 4 5 7-11-4-2 6z" class="fill-accent" />
        <path d="M59-42l6-4 8 4-8 3z" class="fill-brand" />
      </g>
    </g>
  </g>
</template>
