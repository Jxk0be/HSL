<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import UiButton from '@/components/ui/UiButton.vue'
import UiCard from '@/components/ui/UiCard.vue'
import UiInput from '@/components/ui/UiInput.vue'
import StreamPlayer from '@/components/broadcast/StreamPlayer.vue'
import { setVod } from '@/composables/useBroadcasts'
import { useToast } from '@/composables/useToast'
import { useAuthStore } from '@/stores/auth'
import { isStreamUrl, streamPlatform } from '@/lib/broadcast'
import type { MatchCardData } from '@/composables/useMatches'

/** Match page: the replay player, and for the match's caster (or an admin) the replay link form. */
const props = defineProps<{ match: MatchCardData }>()
const emit = defineEmits<{ saved: [] }>()

const auth = useAuthStore()
const toast = useToast()

const started = computed(() => new Date(props.match.scheduledAt).getTime() <= Date.now())
const canEdit = computed(
  () =>
    started.value &&
    !props.match.broadcastLive &&
    props.match.status !== 'cancelled' &&
    (auth.isAdmin || (auth.isCaster && (!props.match.broadcastBy || props.match.broadcastBy === auth.user?.id))),
)

// Nothing loads from the streaming site (and the player takes no room) until the viewer presses play.
const playing = ref(false)
/** The link form: open when there's no replay yet, otherwise behind "Change link". */
const editing = ref(false)
const url = ref('')
watch(
  () => props.match.vodUrl,
  (v) => {
    url.value = v ?? ''
    playing.value = false
    editing.value = false
  },
  { immediate: true },
)
const urlError = computed(() => (url.value.trim() && !isStreamUrl(url.value) ? 'Use an https:// link to Twitch, YouTube or Kick.' : undefined))
const saving = ref(false)

async function save(clear = false) {
  saving.value = true
  const r = await setVod(props.match.id, clear ? '' : url.value)
  saving.value = false
  if (!r.ok) return toast.error(r.message)
  editing.value = false
  toast.success(clear ? 'Replay removed.' : 'Replay saved. It shows here and on the Watch page.')
  emit('saved')
}
</script>

<template>
  <UiCard v-if="match.vodUrl || canEdit" id="replay" :padded="false" class="scroll-mt-24">
    <div v-if="match.vodUrl" class="flex flex-wrap items-center gap-x-4 gap-y-2" :class="canEdit ? 'pr-4 sm:pr-5' : ''">
      <button type="button" class="group ring-focus flex min-w-0 flex-1 items-center gap-3 py-3 pl-4 text-left transition-colors hover:bg-surface-2 sm:pl-5" :aria-expanded="playing" @click="playing = !playing">
        <span class="grid size-10 shrink-0 place-items-center rounded-full bg-brand text-on-brand transition group-hover:bg-brand-strong" aria-hidden="true">
          <svg v-if="playing" viewBox="0 0 20 20" class="size-4" fill="currentColor"><path d="M4 4h12v12H4z" /></svg>
          <svg v-else viewBox="0 0 20 20" class="ml-0.5 size-5" fill="currentColor"><path d="M6 4l10 6-10 6z" /></svg>
        </span>
        <span class="min-w-0">
          <span class="block font-heading text-lg leading-tight">{{ playing ? 'Close the replay' : 'Watch the replay' }}</span>
          <span class="block truncate text-xs text-muted">{{ match.home.tag }} vs {{ match.away.tag }} on {{ streamPlatform(match.vodUrl) }}</span>
        </span>
      </button>
      <UiButton v-if="canEdit" size="sm" variant="ghost" :aria-expanded="editing" @click="editing = !editing">{{ editing ? 'Cancel' : 'Change link' }}</UiButton>
    </div>
    <div v-if="match.vodUrl && playing" class="px-4 pt-1 pb-4 sm:px-5 sm:pb-5">
      <StreamPlayer :url="match.vodUrl" :title="`${match.home.tag} vs ${match.away.tag} replay`" />
    </div>

    <form
      v-if="canEdit && (editing || !match.vodUrl)"
      class="flex flex-col gap-3 px-4 py-3 sm:flex-row sm:items-end sm:px-5"
      :class="match.vodUrl ? 'border-t border-line' : ''"
      @submit.prevent="save()">
      <div class="flex-1">
        <UiInput
          v-model="url"
          label="Replay link (Twitch, YouTube or Kick)"
          type="url"
          placeholder="https://www.twitch.tv/videos/…"
          :error="urlError"
          autocomplete="off"
        />
      </div>
      <div class="flex gap-2">
        <UiButton type="submit" size="sm" :loading="saving" :disabled="!url.trim() || Boolean(urlError)">Save replay</UiButton>
        <UiButton v-if="match.vodUrl" size="sm" variant="ghost" :disabled="saving" @click="save(true)">Remove</UiButton>
      </div>
    </form>
  </UiCard>
</template>
