<script setup lang="ts">
import ReplayTile from '@/components/broadcast/ReplayTile.vue'
import type { WatchMatch } from '@/composables/useBroadcasts'

/** An opponent's replays, or the "No VOD found" note. */
defineProps<{ teamName: string; replays: WatchMatch[] }>()
</script>

<template>
  <ul v-if="replays.length" class="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3">
    <li v-for="r in replays" :key="r.id" class="min-w-0"><ReplayTile :match="r" /></li>
  </ul>
  <div v-else class="chamfer texture-crack relative flex items-center gap-4 border border-line bg-surface px-4 py-5 sm:px-5">
    <svg viewBox="0 0 24 24" class="size-8 shrink-0 text-faint" fill="none" stroke="currentColor" stroke-width="1.5" aria-hidden="true">
      <path d="M3 6h12v12H3zM15 10.5l6-3.5v10l-6-3.5M2 3l20 18" stroke-linecap="square" />
    </svg>
    <div>
      <p class="font-heading text-xl leading-tight">No VOD found</p>
      <p class="mt-0.5 text-sm text-muted">We don't have a replay of {{ teamName }} yet. It shows up here as soon as one is linked.</p>
    </div>
  </div>
</template>
