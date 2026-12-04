<script setup lang="ts">
withDefaults(
  defineProps<{
    /** Small tracked-caps label above the title. */
    eyebrow?: string
    title?: string
    padded?: boolean
    as?: string
    /**
     * Top hairline: 'red' (the name is kept so pages compile) is the gold accent, for the one card
     * that needs the viewer's action; 'neutral' is a bone hairline.
     */
    accent?: 'red' | 'neutral'
    /** Cracked-stone texture (formerly stripes). */
    striped?: boolean
    /** Hover state for clickable cards. */
    interactive?: boolean
  }>(),
  { padded: true, as: 'section' },
)
</script>

<template>
  <!-- One cut corner (top right); the border follows the cut via --chamfer-line. -->
  <component
    :is="as"
    class="chamfer relative border border-line bg-surface"
    :class="[
      padded ? 'p-5 sm:p-6' : '',
      accent ? 'card-accent' : '',
      striped ? 'texture-crack' : '',
      interactive ? 'transition-colors duration-150 hover:border-line-strong hover:bg-surface-2 hover:[--chamfer-line:var(--color-line-strong)]' : '',
    ]"
    :style="
      accent === 'neutral'
        ? { '--card-accent': 'rgb(236 231 222 / 0.35)', '--chamfer-line': 'rgb(236 231 222 / 0.35)' }
        : accent === 'red'
          ? { '--chamfer-line': 'var(--color-accent)' }
          : undefined
    "
  >
    <header
      v-if="title || eyebrow || $slots.actions"
      class="mb-4 flex items-start justify-between gap-4"
      :class="padded ? '' : 'px-5 pt-5 sm:px-6 sm:pt-6'"
    >
      <div>
        <p v-if="eyebrow" class="eyebrow text-muted">{{ eyebrow }}</p>
        <h2 v-if="title" class="font-heading text-2xl leading-tight text-text" :class="eyebrow ? 'mt-1' : ''">{{ title }}</h2>
      </div>
      <div v-if="$slots.actions" class="shrink-0">
        <slot name="actions" />
      </div>
    </header>
    <slot />
  </component>
</template>
