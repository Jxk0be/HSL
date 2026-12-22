<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { largeAvatar } from '@/lib/avatar'

const props = withDefaults(
  defineProps<{
    src?: string | null
    name?: string | null
    size?: 'xs' | 'sm' | 'md' | 'lg' | 'xl' | '2xl'
    /** Decorative when the name is shown next to it. */
    decorative?: boolean
  }>(),
  { size: 'md' },
)

const failed = ref(false)
watch(
  () => props.src,
  () => (failed.value = false),
)

const initials = computed(() => {
  const n = (props.name ?? '').trim()
  if (!n) return '?'
  const parts = n.split(/[\s_.-]+/).filter(Boolean)
  return ((parts[0]?.[0] ?? '') + (parts[1]?.[0] ?? '')).toUpperCase() || '?'
})

const sizes = {
  xs: 'size-6 text-[0.6rem]', sm: 'size-8 text-xs', md: 'size-10 text-sm', lg: 'size-16 text-xl',
  xl: 'size-24 text-3xl sm:size-32 sm:text-4xl',
  '2xl': 'size-36 text-5xl sm:size-32 sm:text-4xl lg:size-56 lg:text-7xl',
}
/** The biggest size needs a bigger file than Discord sends by default. */
const imageSrc = computed(() => (props.src && props.size === '2xl' ? largeAvatar(props.src) : props.src))
</script>

<template>
  <span
    class="inline-grid shrink-0 place-items-center overflow-hidden rounded-sm border border-line-strong bg-surface-3 font-heading text-muted"
    :class="sizes[size]"
    :role="decorative ? undefined : 'img'"
    :aria-label="decorative ? undefined : name || 'Player'"
    :aria-hidden="decorative || undefined"
  >
    <img
      v-if="imageSrc && !failed"
      :src="imageSrc"
      alt=""
      class="size-full object-cover"
      loading="lazy"
      referrerpolicy="no-referrer"
      @error="failed = true"
    />
    <template v-else>{{ initials }}</template>
  </span>
</template>
