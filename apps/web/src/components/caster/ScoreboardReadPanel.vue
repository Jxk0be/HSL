<script setup lang="ts">
import UiButton from '@/components/ui/UiButton.vue'
import type { MapRead } from '@/composables/useScoreboardRead'
import type { Side } from '@/lib/casterStats'

/** What to check after a screenshot filled in a map: warnings, unknown names, close matches. */
defineProps<{ read: MapRead; tags: Record<Side, string> }>()
defineEmits<{ undo: []; dismiss: [] }>()
</script>

<template>
  <section
    aria-label="Filled in from the screenshot"
    class="chamfer relative flex flex-col gap-3 border border-line bg-surface p-4 text-sm"
    :class="read.warnings.length || read.items.length ? 'card-accent' : ''"
  >
    <div class="flex flex-wrap items-center gap-x-4 gap-y-2">
      <p class="min-w-0 flex-1 basis-60">
        <strong>Filled in from the screenshot.</strong>
        <span class="text-muted"> Check the numbers below before you save: it can misread one.</span>
      </p>
      <div class="flex gap-2">
        <UiButton size="sm" variant="ghost" @click="$emit('undo')">Undo</UiButton>
        <UiButton size="sm" variant="ghost" @click="$emit('dismiss')">Hide</UiButton>
      </div>
    </div>
    <ul v-if="read.warnings.length" class="flex flex-col gap-1 text-loss">
      <li v-for="w in read.warnings" :key="w">{{ w }}</li>
    </ul>
    <ul v-if="read.items.length" class="flex flex-col gap-1">
      <li v-for="i in read.items" :key="`${i.side}:${i.index}`">
        <span class="text-muted">{{ tags[i.side] }}, row {{ i.index + 1 }}:</span>
        <template v-if="i.kind === 'pick'"> choose who “{{ i.board }}” is. The name is remembered on this device.</template>
        <template v-else> “{{ i.board }}” was matched to {{ i.filled.name }}. Is that right?</template>
      </li>
    </ul>
  </section>
</template>
