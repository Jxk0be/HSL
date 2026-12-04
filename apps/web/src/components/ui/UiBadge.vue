<script setup lang="ts">
type Variant = 'neutral' | 'accent' | 'win' | 'loss' | 'outline' | 'live'

withDefaults(defineProps<{ variant?: Variant }>(), { variant: 'neutral' })

const variants: Record<Variant, string> = {
  neutral: 'bg-surface-3 text-muted border-line-strong',
  // Highlight (captain, staff role, featured): bone outline. Gold is kept for live.
  accent: 'bg-transparent text-text border-text/50',
  win: 'bg-win-soft text-win border-win/40',
  loss: 'bg-loss-soft text-loss border-loss/40',
  outline: 'bg-transparent text-muted border-line-strong',
  live: 'bg-accent text-on-accent border-accent',
}
</script>

<template>
  <span
    class="inline-flex items-center gap-1.5 border px-2 py-0.5 text-[0.625rem] leading-4 font-bold tracking-[0.14em] whitespace-nowrap uppercase"
    :class="variants[variant]"
  >
    <span
      v-if="variant === 'live'"
      class="size-1.5 animate-pulse rounded-full bg-on-accent motion-reduce:animate-none"
      aria-hidden="true"
    />
    <slot />
  </span>
</template>
