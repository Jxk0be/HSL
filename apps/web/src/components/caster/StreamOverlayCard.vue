<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import CasterNameplate from '@/components/caster/CasterNameplate.vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCheckbox from '@/components/ui/UiCheckbox.vue'
import UiInput from '@/components/ui/UiInput.vue'
import UiLoader from '@/components/ui/UiLoader.vue'
import UiSelect from '@/components/ui/UiSelect.vue'
import { useCasterOverlay } from '@/composables/useCasterOverlay'
import { useToast } from '@/composables/useToast'
import { cleanOverlayName, OVERLAY_NAME_MAX, overlayPath, parseSavedOverlay, SOURCE_SIZE, type OverlaySize } from '@/lib/casterOverlay'
import { copyText } from '@/lib/clipboard'
import { renderNameplate } from '@/lib/nameplateCanvas'

/** Desk tab: the caster's nameplate for their stream, as an OBS Browser Source link or a PNG. */
const props = defineProps<{ userId: string }>()
const toast = useToast()
const { caster, loading } = useCasterOverlay(props.userId)

const KEY = `hal:caster-overlay:${props.userId}`
function saved(): string | null {
  try {
    return localStorage.getItem(KEY)
  } catch {
    return null
  }
}
const options = ref(parseSavedOverlay(saved()))
watch(
  options,
  (o) => {
    try {
      localStorage.setItem(KEY, JSON.stringify(o))
    } catch {
      // Not saved; the link still works.
    }
  },
  { deep: true },
)

const sizes: { value: OverlaySize; label: string }[] = [
  { value: 'full', label: 'Full' },
  { value: 'compact', label: 'Small' },
]
const typed = computed(() => cleanOverlayName(options.value.name))
const name = computed(() => typed.value || caster.value?.name || '')
const team = computed(() => (options.value.showTeam ? (caster.value?.team ?? null) : null))
const path = computed(() => overlayPath(props.userId, options.value))
const nameError = computed(() => {
  if ([...options.value.name.trim()].length > OVERLAY_NAME_MAX) return `Only the first ${OVERLAY_NAME_MAX} characters are shown.`
  return name.value ? undefined : 'Type the name to show on your stream.'
})

async function copyLink() {
  if (await copyText(`${window.location.origin}${path.value}`)) toast.success('Overlay link copied. Add it to OBS as a Browser Source.')
  else toast.error("Couldn't copy the link. Open the overlay and copy its address instead.")
}

const saving = ref(false)
async function downloadPng() {
  saving.value = true
  try {
    const canvas = await renderNameplate({ name: name.value, team: team.value, size: options.value.size })
    const blob = await new Promise<Blob | null>((done) => canvas.toBlob(done, 'image/png'))
    if (!blob) throw new Error('empty image')
    const url = URL.createObjectURL(blob)
    const a = document.createElement('a')
    a.href = url
    a.download = 'hsl-caster-overlay.png'
    a.click()
    setTimeout(() => URL.revokeObjectURL(url), 10_000)
  } catch {
    toast.error("Couldn't make the image. Please try again.")
  } finally {
    saving.value = false
  }
}
</script>

<template>
  <section aria-labelledby="stream-overlay" class="chamfer relative border border-line bg-surface p-4 sm:p-5">
    <h2 id="stream-overlay" class="eyebrow-line mb-3 text-muted">Stream overlay</h2>
    <UiLoader v-if="loading" size="panel" label="Loading your overlay…" />
    <div v-else class="grid grid-cols-1 gap-5 lg:grid-cols-[minmax(0,1fr)_20rem]">
      <div class="flex min-w-0 flex-col gap-4">
        <div class="grid min-h-40 place-items-center border border-line bg-track p-4 sm:p-6">
          <CasterNameplate v-if="name" :name="name" :team="team" :size="options.size" class="max-w-full min-w-0" />
          <p v-else class="text-sm text-muted">Type a name to see your overlay.</p>
        </div>
        <div class="flex flex-wrap gap-3">
          <UiButton :disabled="!name" @click="copyLink">Copy overlay link</UiButton>
          <UiButton variant="secondary" :disabled="!name" :loading="saving" @click="downloadPng">Download PNG</UiButton>
          <UiButton v-if="name" variant="ghost" :href="path">Open overlay</UiButton>
        </div>
        <p class="text-xs text-muted">
          In OBS or Streamlabs, add a Browser Source, paste the link and set the width to {{ SOURCE_SIZE[options.size].width }} and the height to
          {{ SOURCE_SIZE[options.size].height }}. The background is see-through. Your Activision ID, team and logo update by themselves; if you
          change the options here, copy the link again. A PNG never updates.
        </p>
      </div>
      <div class="flex flex-col gap-4">
        <UiInput
          v-model="options.name"
          label="Name"
          :placeholder="caster?.name ?? 'Your caster name'"
          :hint="caster?.name ? 'Leave empty to use your Activision ID.' : undefined"
          :error="nameError"
          autocomplete="off"
        />
        <UiSelect :model-value="options.size" label="Size" :options="sizes" @update:model-value="options.size = $event || 'full'" />
        <UiCheckbox
          v-if="caster?.team"
          v-model="options.showTeam"
          label="Show my team"
          description="Turn this off if you'd rather look neutral while casting."
        />
        <p v-else class="text-xs text-muted">Join a team this season and its logo and name show here too.</p>
      </div>
    </div>
  </section>
</template>
