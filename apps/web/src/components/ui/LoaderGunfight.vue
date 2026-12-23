<script setup lang="ts">
import { useId } from 'vue'
import { GROUND, HERO_X, RIVAL_X, type SceneFrame } from '@/lib/loaderScene'
import LoaderSandbags from './LoaderSandbags.vue'
import LoaderSoldier from './LoaderSoldier.vue'

/** LoaderCartoon's gunfight: draws one frame of lib/loaderScene.ts. */
defineProps<{ scene: SceneFrame }>()
const clipId = useId()
</script>

<template>
  <g>
    <clipPath :id="clipId"><rect x="-40" y="-60" width="400" :height="GROUND + 60" /></clipPath>
    <g :clip-path="`url(#${clipId})`">
      <g :transform="`translate(${HERO_X} ${GROUND})`"><LoaderSoldier :pose="scene.hero" /></g>
      <g :transform="`translate(${RIVAL_X} ${GROUND}) scale(-1 1)`"><LoaderSoldier :pose="scene.rival" rival :alarmed="scene.alarm" /></g>
    </g>

    <!-- Cover: sandbags for us, a crate for him -->
    <LoaderSandbags />
    <g class="stroke-bg" stroke-width="2.5" stroke-linejoin="round">
      <path d="M218 131h62v34h-62z" class="fill-accent-dim" />
      <path d="M224 137h50v22h-50zM224 159l50-22" />
    </g>
    <path d="M14 165h292" class="stroke-line-strong" stroke-width="2" stroke-linecap="round" />

    <!-- Rounds and shell casings -->
    <path
      v-for="(b, i) in scene.tracers"
      :key="`b${i}`"
      d="M-9 0h18"
      :transform="`translate(${b.x.toFixed(1)} ${b.y.toFixed(1)}) rotate(${b.angle})`"
      :class="b.ours ? 'stroke-accent-strong' : 'stroke-text'"
      stroke-width="2.5"
      stroke-linecap="round"
    />
    <rect
      v-for="(c, i) in scene.shells"
      :key="`c${i}`"
      x="-3"
      y="-1.3"
      width="6"
      height="2.6"
      rx="0.8"
      class="fill-accent"
      :transform="`translate(${c.x.toFixed(1)} ${c.y.toFixed(1)}) rotate(${c.spin.toFixed(0)})`"
    />

    <path v-if="scene.alarm" d="M247 48h7l-2 16h-3zM248 67h5v5h-5z" class="fill-text" />
    <path
      v-if="scene.hit !== null"
      d="M-15-15l9 9M15-15l-9 9M-15 15l9-9M15 15l-9-9"
      class="stroke-text"
      stroke-width="3"
      stroke-linecap="round"
      :transform="`translate(${RIVAL_X} 106) scale(${(1.35 - scene.hit * 0.45).toFixed(2)})`"
    />
    <text
      v-if="scene.score !== null"
      :x="RIVAL_X - 25"
      :y="66 - scene.score * 22"
      :opacity="Math.min(1, (1 - scene.score) * 2.5)"
      text-anchor="middle"
      class="fill-accent font-heading text-2xl"
    >
      +100
    </text>
  </g>
</template>
