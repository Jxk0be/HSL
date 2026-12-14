<script setup lang="ts">
import UiButton from '@/components/ui/UiButton.vue'
import TeamBanner from './TeamBanner.vue'

defineProps<{ bannerUrl: string | null; busy: boolean }>()
const emit = defineEmits<{ upload: [file: File]; remove: [] }>()

function onFile(e: Event) {
  const input = e.target as HTMLInputElement
  const file = input.files?.[0]
  if (file) emit('upload', file)
  input.value = ''
}
</script>

<template>
  <div class="flex flex-col gap-3">
    <div class="chamfer texture-crack relative aspect-[3/1] overflow-hidden border border-line bg-surface-2">
      <TeamBanner v-if="bannerUrl" :src="bannerUrl" alt="Current team banner" class="size-full" />
    </div>
    <p class="text-sm text-muted">A wide 3:1 image (1500 × 500, say) for the top of your team page. The whole image always shows; other shapes get blurred edges. It's converted to WebP (1600px wide max).</p>
    <div class="flex flex-wrap gap-2">
      <label
        class="chamfer chamfer-sm relative inline-flex h-11 cursor-pointer items-center border border-line bg-chip px-4 font-heading text-sm tracking-wide text-text uppercase focus-within:outline-2 focus-within:outline-accent hover:border-line-strong"
      >
        {{ bannerUrl ? 'Replace banner' : 'Upload banner' }}
        <input type="file" accept="image/png,image/jpeg,image/webp" class="sr-only" :disabled="busy" @change="onFile" />
      </label>
      <UiButton v-if="bannerUrl" variant="ghost" :disabled="busy" @click="emit('remove')">Remove</UiButton>
    </div>
  </div>
</template>
