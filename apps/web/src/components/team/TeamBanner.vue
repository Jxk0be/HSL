<script setup lang="ts">
/**
 * A team's banner, always whole: the image fits inside the box (never cropped) and a blurred, dimmed
 * copy of it fills whatever space its shape leaves. The size comes from the caller's class.
 */
withDefaults(defineProps<{ src: string; alt?: string; lazy?: boolean }>(), { alt: '', lazy: false })
</script>

<template>
  <div class="relative overflow-hidden bg-bg">
    <img
      :src="src"
      alt=""
      aria-hidden="true"
      class="absolute inset-0 size-full scale-125 object-cover opacity-50 blur-xl"
      :loading="lazy ? 'lazy' : undefined"
      decoding="async"
    />
    <img
      :src="src"
      :alt="alt"
      class="absolute inset-0 size-full object-contain"
      :loading="lazy ? 'lazy' : undefined"
      decoding="async"
    />
  </div>
</template>
