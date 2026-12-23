<script setup lang="ts">
import { computed, useId } from 'vue'
import { GROUND, HERO_X } from '@/lib/loaderScene'
import { TANK_X, type TankFrame } from '@/lib/tankScene'
import LoaderGrenade from './LoaderGrenade.vue'
import LoaderSandbags from './LoaderSandbags.vue'
import LoaderSoldier from './LoaderSoldier.vue'

/** LoaderCartoon's grenade against a tank: draws one frame of lib/tankScene.ts. */
const props = defineProps<{ scene: TankFrame }>()
const id = useId()

const at = (s: { x: number; y: number; spin?: number }) => `translate(${s.x.toFixed(1)} ${s.y.toFixed(1)})${s.spin === undefined ? '' : ` rotate(${s.spin.toFixed(1)})`}`
const armor = computed(() => (props.scene.tank.wrecked ? 'fill-line-strong' : 'fill-faint'))
const metal = computed(() => (props.scene.tank.wrecked ? 'fill-line' : 'fill-line-strong'))

const star = (points: number, outer: number, inner: number) =>
  `M${Array.from({ length: points * 2 }, (_, i) => {
    const a = (i * Math.PI) / points
    const r = i % 2 ? inner : outer * (i % 4 ? 0.8 : 1)
    return `${(r * Math.sin(a)).toFixed(1)} ${(-r * Math.cos(a)).toFixed(1)}`
  }).join('L')}z`
const BLAST = star(11, 62, 34)
const CORE = star(9, 36, 20)
</script>

<template>
  <g>
    <!-- Hides what's below the ground, and fades out the tank and its shell at the edges -->
    <linearGradient :id="`${id}-fade`" gradientUnits="userSpaceOnUse" x1="-40" x2="360" y1="0" y2="0">
      <stop offset="0" stop-color="white" stop-opacity="0" />
      <stop offset="0.12" stop-color="white" />
      <stop offset="0.86" stop-color="white" />
      <stop offset="1" stop-color="white" stop-opacity="0" />
    </linearGradient>
    <mask :id="`${id}-mask`" maskUnits="userSpaceOnUse" x="-40" y="-80" width="400" :height="GROUND + 80">
      <rect x="-40" y="-80" width="400" :height="GROUND + 80" :fill="`url(#${id}-fade)`" />
    </mask>

    <g :mask="`url(#${id}-mask)`">
      <g :transform="at(scene.shake)">
        <g :transform="`${at(scene.commander)} scale(-0.7 0.7)`">
          <LoaderSoldier :pose="scene.commander.pose" rival :alarmed="scene.alarm" />
        </g>

        <g :transform="`translate(${scene.tank.x.toFixed(1)} ${GROUND})`" class="stroke-bg" stroke-width="2.5" stroke-linejoin="round" stroke-linecap="round">
          <!-- Turret and barrel -->
          <g :transform="`translate(${scene.tank.turret.x.toFixed(1)} ${scene.tank.turret.y.toFixed(1)}) rotate(${scene.tank.turret.spin.toFixed(1)} 4 -50)`">
            <g :transform="`translate(${scene.tank.recoil.toFixed(1)} 0)`">
              <path d="M-72-60h54v8h-54z" :class="armor" />
              <path d="M-82-63h13v14h-13z" :class="metal" />
            </g>
            <path d="M-28-40l7-26h42l13 26z" :class="armor" />
            <path d="M-14-59h16v7h-16z" :class="metal" />
            <path d="M22-60h11v13h-6z" :class="metal" />
            <path d="M-13-69h38v5h-38z" :class="metal" />
            <path v-if="!scene.tank.wrecked" d="M25-67l9-17 5 2-8 17z" :class="armor" />
          </g>
          <!-- Hull -->
          <path d="M-60-24l12-19h94l12 19z" :class="armor" />
          <path d="M-44-37h12M-26-37h12M24-37h14" />
          <!-- Tracks and road wheels -->
          <rect x="-58" y="-25" width="116" height="25" rx="12.5" :class="metal" />
          <g v-for="wx in [-42, -21, 0, 21, 42]" :key="wx" :transform="`translate(${wx} -12) rotate(${scene.tank.wheels.toFixed(0)})`">
            <circle r="8.5" :class="scene.tank.wrecked ? 'fill-line-strong' : 'fill-muted'" />
            <path d="M-4 0h8M0-4v8" stroke-width="1.8" />
          </g>
          <g v-if="scene.tank.flash" stroke="none">
            <path d="M-82-56l-9-15-2 9-17-6 8 9-15 3 15 4-7 9 16-6 3 8z" class="fill-accent" />
            <path d="M-83-56l-9-5-11 5 11 4z" class="fill-brand" />
          </g>
        </g>

        <circle v-for="(s, i) in scene.smoke" :key="`s${i}`" :cx="s.x.toFixed(1)" :cy="s.y.toFixed(1)" :r="s.r.toFixed(1)" :opacity="s.opacity.toFixed(2)" class="fill-muted" />

        <g :transform="`translate(${HERO_X} ${GROUND})`"><LoaderSoldier :pose="scene.hero" /></g>
        <LoaderSandbags />

        <path v-if="scene.shell" d="M-12 0l9-4.5h17v9h-17z" :transform="at(scene.shell)" class="fill-accent-strong stroke-bg" stroke-width="2" stroke-linejoin="round" />
        <path v-for="(d, i) in scene.debris" :key="`d${i}`" d="M-4-3l7-1 2 5-6 3z" :transform="at(d)" :class="i % 3 === 0 ? 'fill-accent' : 'fill-faint'" class="stroke-bg" stroke-width="1.5" />
      </g>
    </g>
    <path d="M14 165h292" class="stroke-line-strong" stroke-width="2" stroke-linecap="round" />

    <LoaderGrenade v-if="scene.grenade" :transform="at(scene.grenade)" />
    <path v-if="scene.alarm" d="M243 33h7l-2 16h-3zM244 52h5v5h-5z" class="fill-text" />
    <g
      v-if="scene.blast !== null"
      :transform="`translate(${TANK_X + 4} 100) rotate(${(scene.blast * 14).toFixed(1)}) scale(${(0.35 + 0.85 * (1 - (1 - scene.blast) ** 3)).toFixed(2)})`"
      :opacity="Math.min(1, (1 - scene.blast) * 2.2).toFixed(2)"
    >
      <path :d="BLAST" class="fill-accent stroke-bg" stroke-width="2.5" stroke-linejoin="round" />
      <path :d="CORE" class="fill-brand" />
    </g>
    <text
      v-if="scene.score !== null"
      :x="TANK_X - 50"
      :y="62 - scene.score * 22"
      :opacity="Math.min(1, (1 - scene.score) * 2.5)"
      text-anchor="middle"
      class="fill-accent font-heading text-2xl"
    >
      +500
    </text>
  </g>
</template>
