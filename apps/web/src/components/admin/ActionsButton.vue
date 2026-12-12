<script setup lang="ts">
/** The "Actions" button on a Control center list row; opens the row's ActionsMenu. */
defineProps<{ id: string; menuId: string; open: boolean; /** What the actions are for (screen readers). */ subject: string }>()
defineEmits<{ toggle: [] }>()
</script>

<template>
  <button
    :id="id"
    type="button"
    class="chamfer chamfer-sm relative flex h-9 items-center gap-2 border border-line-strong px-3 text-sm font-semibold ring-focus [--chamfer-line:var(--color-line-strong)]"
    aria-haspopup="menu"
    :aria-expanded="open"
    :aria-controls="menuId"
    @click="$emit('toggle')"
  >
    Actions<span class="sr-only"> for {{ subject }}</span>
    <svg viewBox="0 0 16 16" class="size-3.5 transition-transform" :class="open ? 'rotate-180' : ''" fill="none" aria-hidden="true">
      <path d="m4 6 4 4 4-4" stroke="currentColor" stroke-width="1.5" />
    </svg>
  </button>
</template>
