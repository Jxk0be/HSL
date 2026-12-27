<script setup lang="ts">
import { onBeforeUnmount, onMounted, ref } from 'vue'
import logo from '@/assets/brand/logo-960.webp'

/**
 * The stone face at poster size, in the dark: heat glows up through it from below, and a torch
 * lights the stone around the pointer. With no mouse (or before it moves) the torch rests on the eyes.
 * The logo itself never moves, only the light on it does. Decorative. The parent positions it.
 */
const REST = { x: '50%', y: '36%' }
const root = ref<HTMLElement | null>(null)
const at = ref(REST)

let area: HTMLElement | null = null
let frame = 0
function move(e: PointerEvent) {
  if (e.pointerType !== 'mouse') return
  cancelAnimationFrame(frame)
  frame = requestAnimationFrame(() => {
    const box = root.value?.getBoundingClientRect()
    if (box?.width) at.value = { x: `${((e.clientX - box.left) / box.width) * 100}%`, y: `${((e.clientY - box.top) / box.height) * 100}%` }
  })
}
function rest() {
  cancelAnimationFrame(frame)
  at.value = REST
}
// The whole hero is the torch's area, so the light arrives before the pointer reaches the face.
onMounted(() => {
  area = root.value?.closest('section') ?? null
  area?.addEventListener('pointermove', move, { passive: true })
  area?.addEventListener('pointerleave', rest)
})
onBeforeUnmount(() => {
  rest()
  area?.removeEventListener('pointermove', move)
  area?.removeEventListener('pointerleave', rest)
})
</script>

<template>
  <div ref="root" class="face pointer-events-none select-none" :style="{ '--tx': at.x, '--ty': at.y, '--art': `url(${logo})` }" aria-hidden="true">
    <div class="halo" />
    <img :src="logo" width="896" height="1202" alt="" draggable="false" decoding="async" class="stone" />
    <img :src="logo" width="896" height="1202" alt="" draggable="false" decoding="async" class="stone lit" />
    <div class="heat" />
  </div>
</template>

<style>
/* Registered so the torch glides to the pointer instead of jumping (not scoped: names are global). */
@property --tx {
  syntax: '<percentage>';
  inherits: true;
  initial-value: 50%;
}
@property --ty {
  syntax: '<percentage>';
  inherits: true;
  initial-value: 36%;
}
</style>

<style scoped>
.face {
  aspect-ratio: 896 / 1202;
  container-type: size;
  transition:
    --tx 420ms cubic-bezier(0.22, 1, 0.36, 1),
    --ty 420ms cubic-bezier(0.22, 1, 0.36, 1);
}
.stone,
.heat {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
}
.stone {
  filter: brightness(0.42);
}
.lit {
  filter: brightness(1.08) drop-shadow(0 0 1px rgb(236 231 222 / 0.4));
  mask-image: radial-gradient(circle min(24rem, 90cqw) at var(--tx) var(--ty), #000 12%, rgb(0 0 0 / 0.55) 48%, transparent 100%);
}
/* Gold light on the stone only, strongest at the chin. */
.heat {
  background: linear-gradient(to top, #d5a945 8%, rgb(213 169 69 / 0.55) 34%, transparent 66%);
  mask: var(--art) center / 100% 100% no-repeat;
  mix-blend-mode: multiply;
}
.halo {
  position: absolute;
  inset: 8% -30% -20%;
  background: radial-gradient(closest-side, rgb(213 169 69 / 0.26), rgb(213 169 69 / 0.08) 55%, transparent);
  animation: breathe 7s ease-in-out infinite alternate;
}
@keyframes breathe {
  from {
    opacity: 0.6;
  }
}
</style>
