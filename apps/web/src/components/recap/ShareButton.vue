<script setup lang="ts">
import { Share2 } from 'lucide-vue-next'
import UiButton from '@/components/ui/UiButton.vue'
import { useToast } from '@/composables/useToast'
import { copyText } from '@/lib/clipboard'

/** Shares the page: the phone's share sheet where there is one, else copies the link. */
const props = defineProps<{ title: string }>()
const toast = useToast()

async function share() {
  const url = window.location.href.split('#')[0]!
  if (typeof navigator.share === 'function') {
    try {
      await navigator.share({ title: props.title, url })
      return
    } catch (e) {
      // Closing the sheet isn't an error.
      if (e instanceof DOMException && e.name === 'AbortError') return
    }
  }
  if (await copyText(url)) toast.success('Link copied. Paste it in Discord to show the preview.')
  else toast.error("Couldn't copy the link.")
}
</script>

<template>
  <UiButton variant="secondary" size="sm" @click="share">
    <Share2 class="size-4" aria-hidden="true" />
    Share
  </UiButton>
</template>
