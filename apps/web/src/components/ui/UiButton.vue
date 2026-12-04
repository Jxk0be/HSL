<script setup lang="ts">
import { computed } from 'vue'
import { RouterLink, type RouteLocationRaw } from 'vue-router'

/** primary = bone fill; accent = gold, only for the one key action on a screen. */
type Variant = 'primary' | 'accent' | 'secondary' | 'ghost' | 'danger'
type Size = 'sm' | 'md' | 'lg'

const props = withDefaults(
  defineProps<{
    variant?: Variant
    size?: Size
    /** Internal route: renders a RouterLink. */
    to?: RouteLocationRaw
    /** External URL: renders an <a> that opens in a new tab. */
    href?: string
    type?: 'button' | 'submit' | 'reset'
    disabled?: boolean
    loading?: boolean
    block?: boolean
  }>(),
  { variant: 'primary', size: 'md', type: 'button' },
)

const variants: Record<Variant, string> = {
  primary: 'bg-brand text-on-brand hover:bg-brand-strong [--chamfer-line:var(--color-brand)]',
  accent: 'bg-accent text-on-accent hover:bg-accent-strong [--chamfer-line:var(--color-accent)]',
  secondary:
    'bg-surface-2 text-text border border-line-strong hover:border-muted hover:bg-surface-3 [--chamfer-line:var(--color-line-strong)] hover:[--chamfer-line:var(--color-muted)]',
  ghost: 'bg-transparent text-text hover:bg-surface-2 [--chamfer-line:transparent]',
  danger:
    'bg-transparent text-loss border border-loss/50 hover:bg-loss-soft hover:border-loss [--chamfer-line:rgb(240_138_108/0.5)] hover:[--chamfer-line:var(--color-loss)]',
}
const sizes: Record<Size, string> = {
  sm: 'h-8 px-3.5 text-[0.9375rem] chamfer-sm',
  md: 'h-11 px-5 text-base',
  lg: 'h-12 px-7 text-lg',
}

// One cut corner (chamfer); the clip hides outside outlines, so focus is an inset gold ring.
const classes = computed(() => [
  'chamfer ring-focus relative inline-flex items-center justify-center gap-2 font-heading uppercase tracking-[0.08em] whitespace-nowrap',
  'transition-colors duration-150 select-none [--cut:10px]',
  'disabled:pointer-events-none disabled:opacity-50 aria-disabled:pointer-events-none aria-disabled:opacity-50',
  variants[props.variant],
  sizes[props.size],
  props.block ? 'w-full' : '',
])
</script>

<template>
  <RouterLink v-if="to && !disabled" :to="to" :class="classes">
    <slot />
  </RouterLink>
  <a
    v-else-if="href && !disabled"
    :href="href"
    target="_blank"
    rel="noopener noreferrer"
    :class="classes"
  >
    <slot />
    <span class="sr-only"> (opens in a new tab)</span>
  </a>
  <button
    v-else
    :type="type"
    :class="classes"
    :disabled="disabled || loading"
    :aria-busy="loading || undefined"
  >
    <span
      v-if="loading"
      class="size-3.5 animate-spin rounded-full border-2 border-current border-r-transparent"
      aria-hidden="true"
    />
    <slot />
  </button>
</template>
