<script setup lang="ts">
import { ref, watch } from 'vue'
import type { NameplateTeam, OverlaySize } from '@/lib/casterOverlay'
import { renderNameplate } from '@/lib/nameplateCanvas'

/** The stream nameplate as a canvas, never wider than its box. The old one stays up until the new one is drawn. */
const props = defineProps<{ name: string; team: NameplateTeam | null; size: OverlaySize }>()
const host = ref<HTMLElement>()
let run = 0

watch(
  [host, () => props.name, () => props.size, () => props.team],
  async () => {
    const mine = ++run
    const canvas = await renderNameplate({ name: props.name, team: props.team, size: props.size })
    if (mine !== run || !host.value) return
    canvas.style.cssText = `display:block;width:${canvas.width / 2}px;max-width:100%;height:auto`
    host.value.replaceChildren(canvas)
  },
  { flush: 'post' },
)
</script>

<template>
  <div ref="host" role="img" :aria-label="`HSL Caster ${name}${team ? `, ${team.name}` : ''}`" />
</template>
