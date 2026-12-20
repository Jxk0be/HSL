<script setup lang="ts">
import { computed, ref, useId, watch } from 'vue'
import UiModal from '@/components/ui/UiModal.vue'
import UiButton from '@/components/ui/UiButton.vue'
import TeamLogo from '@/components/ui/TeamLogo.vue'
import PublicLogNotice from '@/components/admin/PublicLogNotice.vue'
import { confirmMatches, endSeasonLines, type EndSeasonPreview } from '@/lib/endSeason'

/**
 * End the season (Control center → Season, Admins): a bottom sheet on phones, a side drawer from
 * 640px up. Needs a champion and the season name typed in; nothing happens until "End season".
 */
const props = defineProps<{
  preview: EndSeasonPreview | null
  loading: boolean
  submit: (confirm: string) => Promise<{ ok: boolean; message?: string }>
}>()
const open = defineModel<boolean>({ default: false })

const id = useId()
const typed = ref('')
const error = ref<string | null>(null)
const busy = ref(false)

watch(open, (v) => {
  if (!v) return
  typed.value = ''
  error.value = null
})

const lines = computed(() => (props.preview ? endSeasonLines(props.preview) : []))
const blocked = computed(() => !props.preview?.champions.length)
const matches = computed(() => (props.preview ? confirmMatches(typed.value, props.preview.name) : false))

async function onConfirm() {
  if (!props.preview || blocked.value) return
  if (!matches.value) {
    error.value = `Type ${props.preview.name} to confirm.`
    return
  }
  busy.value = true
  const r = await props.submit(typed.value)
  busy.value = false
  if (!r.ok) {
    error.value = r.message ?? 'Something went wrong.'
    return
  }
  open.value = false
}
</script>

<template>
  <UiModal v-model="open" variant="drawer" title="End the season" :description="preview?.name">
    <p v-if="loading && !preview" role="status" class="text-sm text-muted">Checking the season…</p>
    <form v-else-if="preview" class="flex flex-col gap-5" @submit.prevent="onConfirm">
      <div v-if="preview.champions.length" class="chamfer texture-crack relative flex flex-col gap-4 border border-line bg-surface-2 p-4">
        <div v-for="c in preview.champions" :key="c.id" class="flex items-center gap-3">
          <TeamLogo :name="c.name" :tag="c.tag" :logo-url="c.logoUrl" size="md" />
          <div class="min-w-0">
            <p class="eyebrow-line text-muted">{{ c.division ? `${c.division} champion` : 'Champion' }}</p>
            <p class="truncate font-heading text-xl uppercase">{{ c.name }}</p>
          </div>
        </div>
      </div>
      <div v-else role="alert" class="card-accent border border-line bg-surface-2 px-4 py-3">
        <p class="eyebrow mb-1 text-muted">No champion yet</p>
        <p class="text-sm">{{ preview.championProblem ?? 'Finish the playoffs first.' }}</p>
        <p class="mt-2 text-xs text-muted">A season can only end once it has a champion, so the Hall of Champions has a winner for it.</p>
      </div>

      <div class="card-accent border border-line bg-surface-2 px-4 py-3 [--card-accent:rgb(236_231_222/0.35)]">
        <p class="eyebrow mb-1 text-muted">What happens</p>
        <ul class="flex list-disc flex-col gap-1 pl-4 text-sm">
          <li v-for="line in lines" :key="line">{{ line }}</li>
        </ul>
        <p class="mt-2 text-xs text-muted">This can't be undone. The Discord cleanup runs in the background and can take a few minutes.</p>
      </div>

      <div v-if="!blocked" class="flex flex-col gap-1.5">
        <label :for="`${id}-confirm`" class="eyebrow text-muted">
          Type <span class="text-text normal-case">{{ preview.name }}</span> to confirm
        </label>
        <input
          :id="`${id}-confirm`"
          v-model="typed"
          type="text"
          autocomplete="off"
          spellcheck="false"
          class="h-11 border border-line-strong bg-surface-2 px-3 text-sm focus:border-accent focus:outline-none focus-visible:outline-2 focus-visible:outline-accent"
        />
      </div>

      <p v-if="error" role="alert" class="text-sm text-loss">{{ error }}</p>
      <PublicLogNotice />
      <div class="flex flex-wrap justify-end gap-2">
        <UiButton variant="ghost" @click="open = false">Cancel</UiButton>
        <UiButton type="submit" variant="danger" :loading="busy" :disabled="blocked || !matches">End season</UiButton>
      </div>
    </form>
  </UiModal>
</template>
