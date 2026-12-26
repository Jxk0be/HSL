<script setup lang="ts">
import { computed, onBeforeUnmount, ref, watch } from 'vue'
import UiButton from '@/components/ui/UiButton.vue'
import { ACCEPTED_IMAGE_TYPES } from '@/lib/image'
import TeamBanner from './TeamBanner.vue'

/** The flyer in the recruiting form. Nothing uploads until the post is saved: undefined = no change, null = take it off. */
const props = defineProps<{ current: string | null; busy: boolean }>()
const change = defineModel<File | null | undefined>({ required: true })

const preview = ref<string | null>(null)
function clearPreview() {
  if (preview.value) URL.revokeObjectURL(preview.value)
  preview.value = null
}
watch(change, (f) => {
  clearPreview()
  if (f) preview.value = URL.createObjectURL(f)
}, { immediate: true })
onBeforeUnmount(clearPreview)

const shown = computed(() => preview.value ?? (change.value === null ? null : props.current))
const error = ref<string | null>(null)

function onFile(e: Event) {
  const input = e.target as HTMLInputElement
  const file = input.files?.[0]
  input.value = ''
  if (!file) return
  error.value = ACCEPTED_IMAGE_TYPES.includes(file.type) ? null : 'Use a PNG, JPG or WebP image.'
  if (!error.value) change.value = file
}
</script>

<template>
  <div class="flex flex-col gap-2" role="group" aria-label="Flyer">
    <p class="eyebrow text-muted">Flyer (optional)</p>
    <TeamBanner v-if="shown" :src="shown" alt="Your flyer" class="aspect-[4/3] w-full border border-line" />
    <p class="text-xs text-muted">One image, shown whole on your post and in Discord. Keep it clean: rule 3.12 covers flyers, and Staff can remove one.</p>
    <p v-if="error" role="alert" class="text-xs text-loss">{{ error }}</p>
    <div class="flex flex-wrap gap-2">
      <label
        class="chamfer chamfer-sm relative inline-flex h-11 cursor-pointer items-center border border-line bg-chip px-4 font-heading text-sm tracking-wide text-text uppercase focus-within:outline-2 focus-within:outline-offset-[-2px] focus-within:outline-accent hover:border-line-strong"
      >
        {{ shown ? 'Replace flyer' : 'Add a flyer' }}
        <input type="file" :accept="ACCEPTED_IMAGE_TYPES.join(',')" class="sr-only" :disabled="busy" @change="onFile" />
      </label>
      <UiButton v-if="shown" variant="ghost" :disabled="busy" @click="change = current ? null : undefined">Remove</UiButton>
    </div>
  </div>
</template>
