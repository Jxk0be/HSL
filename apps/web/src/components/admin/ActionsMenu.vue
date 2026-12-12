<script setup lang="ts" generic="K extends string">
import { onMounted, useTemplateRef } from 'vue'
import { RouterLink } from 'vue-router'
import { onClickOutside } from '@vueuse/core'
import type { RowAction } from '@/composables/useActionsMenu'

/**
 * A row's actions as labeled tiles, shown under the row (in its flow, so the list's chamfer can't
 * clip it). Render it with v-if while open; it focuses its first action.
 */
defineProps<{ id: string; subject: string; actions: RowAction<K>[]; disabled?: boolean }>()
const emit = defineEmits<{ select: [key: K]; close: []; escape: [] }>()

const menu = useTemplateRef<HTMLElement>('menu')
// Clicks inside a modal an action opened don't close it: closing the modal leaves you where you were.
onClickOutside(menu, () => emit('close'), { ignore: ['[data-actions-toggle]', 'dialog'] })
onMounted(() => menu.value?.querySelector<HTMLElement>('[role="menuitem"]')?.focus())
</script>

<template>
  <div
    :id="id"
    ref="menu"
    role="menu"
    :aria-label="`Actions for ${subject}`"
    class="mt-3 grid grid-cols-1 gap-2 sm:grid-cols-2"
    @keydown.esc="emit('escape')"
  >
    <component
      :is="a.to ? RouterLink : 'button'"
      v-for="a in actions"
      :key="a.key"
      v-bind="a.to ? { to: a.to } : { type: 'button', disabled }"
      role="menuitem"
      class="chamfer chamfer-sm group relative flex items-center gap-3 border bg-surface-2 px-3 py-2.5 text-left transition-colors ring-focus hover:bg-surface-3 focus:bg-surface-3 focus:outline-none disabled:opacity-50"
      :class="a.danger ? 'border-loss/50 hover:border-loss [--chamfer-line:color-mix(in_srgb,var(--color-loss)_50%,transparent)]' : 'border-line-strong hover:border-text [--chamfer-line:var(--color-line-strong)]'"
      @click="a.to ? undefined : emit('select', a.key)"
    >
      <span class="flex min-w-0 flex-1 flex-col"><span class="font-semibold" :class="a.danger ? 'text-loss' : ''">{{ a.label }}</span><span class="text-xs text-muted">{{ a.hint }}</span></span>
      <svg viewBox="0 0 16 16" class="size-4 shrink-0 text-muted transition-transform group-hover:translate-x-0.5 group-hover:text-text" fill="none" aria-hidden="true"><path d="m6 4 4 4-4 4" stroke="currentColor" stroke-width="1.75" /></svg>
    </component>
  </div>
</template>
