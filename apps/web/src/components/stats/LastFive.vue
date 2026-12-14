<script setup lang="ts">
/** A team's last five series as bars, oldest first (`results` is newest first). */
defineProps<{ results: readonly string[] }>()
</script>

<template>
  <span v-if="results.length" class="inline-flex items-center gap-1" role="img" :aria-label="`Last ${results.length}, newest first: ${results.join(' ')}`">
    <span v-for="(x, i) in [...results].reverse()" :key="i" class="h-3 w-1.5" :class="x === 'W' ? 'bg-win' : 'bg-loss/60'" />
  </span>
</template>
